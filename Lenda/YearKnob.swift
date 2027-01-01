import SwiftUI

/// The year on a knob, of which a quarter shows in the corner under the thumb: one slice per
/// day round the rim, with the hours of each calendar stacked in it in colour, and a hand
/// that stays while the days pass under it. Drag to turn, throw to let it run, tap to jump.
/// Under a finger that rests on it the knob grows until its days are large enough to read, and
/// the finger picks one of them. A swipe up does so too, and one down makes it small again. It stays large, to be turned and thrown on, until
/// something else is touched.
struct YearKnob: View {
    @ObservedObject var store: CalendarStore
    let reel: Reel
    /// Set while it shows that it gets larger.
    let isNudged: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isEnabled) private var isEnabled

    /// Finger travel per day when enlarged. Half of what a day takes, so the knob turns
    /// towards the finger and more days are in reach.
    private static let zoomedStep = KnobZoom.largeSpacing / 2

    /// Gesture state, because it also resets when the system cuts a drag short.
    @GestureState private var isTouched = false
    /// Where along the rim the finger took hold, and the position there.
    @State private var grip: (at: CGFloat, position: Double)?
    @State private var isTurning = false
    /// The hold that enlarged it goes on, and the finger points at days.
    @State private var isPicking = false
    /// The swipe has made the knob large or small, and does nothing more.
    @State private var isSpent = false
    /// The finger stopped the wheel, so lifting it again is no tap.
    @State private var hasCaught = false
    @State private var zoom = KnobZoom()
    @State private var clicks = Clicks()

    var body: some View {
        dial
            .accessibilityElement()
            .accessibilityLabel("Year dial")
            .accessibilityHint("Swipe up or down to move a week")
            .accessibilityValue(store.date(at: reel.dialDay).formatted(date: .complete, time: .omitted))
            .accessibilityAction(named: Text(reel.isZoomed ? "Make it small" : "Make it large")) { reel.isZoomed.toggle() }
            .accessibilityAdjustableAction { direction in
                reel.move(to: Double(reel.dialDay + (direction == .increment ? 7 : -7)))
            }
    }

    private var dial: some View {
        KnobScale(store: store, reel: reel, zoom: zoom)
            .frame(width: Knob.box, height: Knob.box)
            .contentShape(.interaction, Knob.Face(radius: reel.isZoomed ? Knob.large : Knob.outer + 10))
            .contentShape(.accessibility, Knob.Face(radius: Knob.outer + 10))
            .gesture(touch)
            .background { TouchWatcher { point, size in
                if reel.isZoomed, hypot(size.width - point.x, size.height - point.y) > Knob.large { reel.isZoomed = false }
            }.allowsHitTesting(false) }    // it listens to the window, and must not cover the page
            .onChange(of: reel.isZoomed) { _, isZoomed in resize(isZoomed) }
            .task(id: store.galendar?.ripples) { await ripple() }
            .task(id: isNudged) { await swell() }
            .task(id: grip != nil && !isTurning && !isSpent) {
                guard grip != nil, !isTurning, !isSpent, !reel.isZoomed else { return }
                try? await Task.sleep(for: .seconds(0.16))    // no longer than telling it from a tap or a turn takes
                if !Task.isCancelled { enlarge() }
            }
            .onChange(of: isEnabled) { if !isEnabled { release() } }
            .onChange(of: isTouched) { _, isTouched in if !isTouched { release() } }
            .onChange(of: reel.dialDay) { old, new in
                if let notch = Notch.passed(from: old, to: new, of: notch) { clicks.play(notch, isChoice: reel.isZoomed) }
            }
    }

    private var touch: some Gesture {
        DragGesture(minimumDistance: 0)
            .updating($isTouched) { _, isTouched, _ in isTouched = true }
            .onChanged { drag in
                guard isEnabled, Knob.isOnRim(drag.startLocation) else { return }    // a key on the cap that is off
                let at = Knob.along(drag.location)
                guard let grip else {
                    hasCaught = reel.stopWheel()
                    endRipple()
                    if !reel.isZoomed { zoom.amount = 0 }    // may be pointing itself out
                    clicks.prepare()
                    return grip = (at, reel.dial)
                }
                if isSpent { return }
                if isPicking {
                    point(at: at)
                } else if isTurning {
                    reel.turn(to: grip.position - Double((at - grip.at) / zoom.spacing))
                } else if hypot(drag.translation.width, drag.translation.height) > 8 {
                    // Up, the knob gets large, and down small again. Along the rim it turns.
                    let pull = Knob.pull(drag.translation, from: drag.startLocation)
                    if let isOut = pull, isOut != reel.isZoomed {
                        isSpent = true
                        reel.isZoomed = isOut
                        return
                    }
                    isTurning = true
                    reel.isHeld = true
                    self.grip = (at, reel.dial)    // start from here, without a jump
                }
            }
            .onEnded { drag in
                if isTurning {
                    let speed = -Double(Knob.speed(drag.velocity, at: drag.location) / zoom.spacing)
                    release(as: Coast(from: reel.dial, speed: speed, in: reel.track.days, isLarge: reel.isZoomed))
                } else if grip != nil, !hasCaught, !isPicking, !isSpent {
                    let day = reel.track.clamp(position(under: Knob.along(drag.location)).rounded())
                    release()
                    if reduceMotion { reel.move(to: day) } else { reel.jump(to: day, taking: 0.35) }
                }
                release()    // a quick tap can be over before `isTouched` is seen to change
            }
    }

    private func resize(_ isLarge: Bool) {
        endRipple()
        withAnimation(reduceMotion ? nil : .snappy(duration: isLarge ? 0.18 : 0.3)) {
            if isLarge { zoom.amount = 1 } else { zoom = KnobZoom() }
        }
    }

    /// At once, or a finger would find other days than it sees.
    private func endRipple() { if zoom.breadth > 0 { (zoom.breadth, zoom.ripple) = (0, 0) } }

    /// Twice out a little and back, as a swipe up would take it all the way.
    private func swell() async {
        guard isNudged, !reduceMotion else { return }
        for _ in 0..<2 {
            guard !Task.isCancelled, !reel.isZoomed, grip == nil else { return }
            withAnimation(.snappy(duration: 0.4)) { zoom.amount = 0.22 }
            try? await Task.sleep(for: .seconds(0.55))
            // A finger finds its days on a knob at rest, so there it is at once.
            guard !reel.isZoomed, grip == nil else { return }
            withAnimation(Task.isCancelled ? nil : .bouncy(duration: 0.5)) { zoom.amount = 0 }
            try? await Task.sleep(for: .seconds(0.5))
        }
    }

    /// Ink that was let go of runs out both ways, and the year draws together to show how far it gets.
    private func ripple() async {
        guard let ripples = store.galendar?.ripples, ripples > 0, !reduceMotion else { return }
        try? await Task.sleep(for: .seconds(0.3))    // once it is small again
        guard !Task.isCancelled, !reel.isZoomed, grip == nil else { return }
        withAnimation(.easeInOut(duration: 0.6)) { zoom.breadth = 1 }
        withAnimation(.linear(duration: 1.8)) { zoom.ripple = 1 }
        try? await Task.sleep(for: .seconds(2.4))
        guard !Task.isCancelled else { return }
        zoom.ripple = 0
        withAnimation(.easeInOut(duration: 0.6)) { zoom.breadth = 0 }
    }

    private func position(under at: CGFloat) -> Double {
        Double(reel.dialDay) + Double((at - zoom.at) / zoom.spacing)
    }

    private func enlarge() {
        guard let at = grip?.at else { return }
        grip = (at, reel.track.clamp(position(under: at)))
        reel.isHeld = true
        reel.isZoomed = true
        isPicking = true
        point(at: at)
        withAnimation(reduceMotion ? nil : .snappy(duration: 0.18)) { zoom.amount = 1 }
    }

    /// The page turns day by day, while the knob turns under the finger.
    private func point(at: CGFloat) {
        guard let grip else { return }
        let target = reel.track.clamp(grip.position + Double((at - grip.at) / Self.zoomedStep))
        let day = target.rounded()
        if day != reel.dial { reel.turn(to: day) }
        // Clear of both edges of the screen, where names would be cut off.
        zoom.at = min(Knob.quarter * 0.85, max(Knob.quarter * 0.15, at))
        zoom.offset = target - day
    }

    /// Knows about weeks because day 0 is the first of one.
    private func notch(_ day: Int) -> Notch {
        if day == store.dayIndex(for: store.today) { return .today }
        let date = store.calendar.dateComponents([.month, .day], from: store.date(at: day))
        return date.day == 1 ? (date.month == 1 ? .year : .month) : day.isMultiple(of: 7) ? .week : .day
    }

    private func release(as coast: Coast? = nil) {
        guard grip != nil else { return }
        grip = nil
        isTurning = false
        isSpent = false
        hasCaught = false
        isPicking = false
        if let coast, reduceMotion {
            reel.turn(to: coast.target)
            reel.endTurn()
        } else if let coast {
            // Read ahead, so that it doesn't have to wait for the calendar on its way.
            for day in stride(from: reel.dial, through: coast.target, by: coast.target < reel.dial ? -7 : 7) { _ = store.day(at: Int(day)) }
            _ = store.day(at: Int(coast.target))
            reel.run(coast)
        } else {
            reel.endTurn()
        }
        // Brings the day that was picked up to where the needle lives.
        withAnimation(reduceMotion ? nil : .snappy(duration: 0.3)) { zoom = KnobZoom(amount: reel.isZoomed ? 1 : 0) }
    }
}

/// Tells where any touch on the window begins, and leaves it to whatever it is for.
struct TouchWatcher: UIViewRepresentable {
    /// Where, and in how large a window.
    let began: (CGPoint, CGSize) -> Void

    /// A finger is still down.
    static var isTouched: Bool { Recogniser.last.map { $0.phase != .ended && $0.phase != .cancelled } ?? false }

    func makeUIView(context: Context) -> Watcher { Watcher() }
    func updateUIView(_ view: Watcher, context: Context) { view.recogniser.began = began }
    static func dismantleUIView(_ view: Watcher, coordinator: ()) { view.recogniser.view?.removeGestureRecognizer(view.recogniser) }

    final class Watcher: UIView {
        let recogniser = Recogniser()
        override func didMoveToWindow() {
            super.didMoveToWindow()
            window?.addGestureRecognizer(recogniser)
        }
    }

    final class Recogniser: UIGestureRecognizer {
        var began: ((CGPoint, CGSize) -> Void)?
        /// The last one, which goes on being told about after this has let it go.
        fileprivate static weak var last: UITouch?
        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
            Self.last = touches.first
            if let view, let touch = touches.first { began?(touch.location(in: view), view.bounds.size) }
            state = .failed    // never in the way of another
        }
    }
}

/// The knob's measures. Its centre is the corner of the screen, and places on it are given
/// as the way along the rim, clockwise from the bottom edge, and the distance from the centre.
enum Knob {
    /// Room for the cap, then the rim.
    static let inner: CGFloat = 112, outer: CGFloat = 160
    /// Its size under a finger that rests on it.
    static let large: CGFloat = 360
    /// The square it is drawn in.
    static let box: CGFloat = 380
    /// Where on the rim distances along it are measured.
    private static let gauge: CGFloat = 136
    /// The way along what shows of it.
    static let quarter = gauge * .pi / 2

    static func point(_ at: CGFloat, _ radius: CGFloat) -> CGPoint {
        CGPoint(x: box - radius * cos(at / gauge), y: box - radius * sin(at / gauge))
    }

    static func along(_ point: CGPoint) -> CGFloat {
        min(quarter, max(0, atan2(box - point.y, box - point.x) * gauge))
    }

    /// How fast along the rim, for a finger at a point.
    static func speed(_ velocity: CGSize, at point: CGPoint) -> CGFloat {
        let (x, y) = (box - point.x, box - point.y), radius = max(inner, hypot(x, y))
        return (velocity.width * y - velocity.height * x) / hypot(x, y) * gauge / radius
    }

    /// Whether a finger goes out from the centre or up, or else in or down. Nil if it follows the rim.
    static func pull(_ way: CGSize, from point: CGPoint) -> Bool? {
        let (x, y) = (box - point.x, box - point.y), radius = max(1, hypot(x, y))
        let out = -(way.width * x + way.height * y) / radius, along = (way.width * y - way.height * x) / radius
        if abs(out) > abs(along) { return out > 0 }
        // Close to the bottom edge the rim itself goes up.
        guard y / radius > 0.4, abs(way.height) > 2.2 * abs(way.width) else { return nil }
        return way.height < 0
    }

    /// The part of the rim between two places along it, narrower towards the centre.
    static func slice(from start: CGFloat, to end: CGFloat, inner: CGFloat, outer: CGFloat) -> Path {
        let a = Angle(radians: Double.pi + Double(start / gauge)), b = Angle(radians: Double.pi + Double(end / gauge)), centre = CGPoint(x: box, y: box)
        return Path { path in
            path.addArc(center: centre, radius: outer, startAngle: a, endAngle: b, clockwise: false)
            path.addArc(center: centre, radius: inner, startAngle: b, endAngle: a, clockwise: true)
            path.closeSubpath()
        }
    }

    static func isOnRim(_ point: CGPoint) -> Bool { hypot(box - point.x, box - point.y) >= inner }

    /// All of it, a little wider than it looks. The cap too, or touches would go through it.
    struct Face: Shape {
        let radius: CGFloat

        func path(in rect: CGRect) -> Path {
            Path { path in
                let centre = CGPoint(x: rect.maxX, y: rect.maxY)
                path.addArc(center: centre, radius: radius, startAngle: .degrees(180), endAngle: .degrees(270), clockwise: false)
                path.addLine(to: centre)
                path.closeSubpath()
            }
        }
    }
}

/// The knob's cap, split along the needle into two keys.
enum CapHalf: Shape {
    case left, top

    func path(in rect: CGRect) -> Path {
        Path { path in
            let corner = CGPoint(x: rect.maxX, y: rect.maxY)
            path.move(to: corner)
            path.addArc(center: corner, radius: Knob.inner, startAngle: .degrees(self == .left ? 180 : 225),
                        endAngle: .degrees(self == .left ? 225 : 270), clockwise: false)
            path.closeSubpath()
        }
    }

    /// In the middle of it, clear of the screen's round corner.
    var centre: CGPoint {
        let angle = (self == .left ? 21.0 : 66.0) * .pi / 180
        return CGPoint(x: Knob.inner - 82 * cos(angle), y: Knob.inner - 82 * sin(angle))
    }
}

extension View {
    /// Makes a label one of the two keys on the knob's cap.
    func onCap(_ half: CapHalf, isPressed: Bool) -> some View {
        scaleEffect(isPressed ? 0.9 : 1)
            .position(half.centre)
            .frame(width: Knob.inner, height: Knob.inner)
            .background { half.fill(DR.ink.opacity(isPressed ? 0.1 : 0)) }
            .contentShape([.interaction, .accessibility], half)
    }
}

/// What the two keys are printed on.
struct KnobCap: View {
    /// Enlarged, the knob has the hand's place taken by the day that is picked.
    let isZoomed: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Circle().fill(DR.key)
            .shadow(color: .black.opacity(0.3), radius: 2, x: -0.5, y: -0.5)
            .frame(width: 2 * Knob.inner, height: 2 * Knob.inner)
            .frame(width: Knob.inner, height: Knob.inner, alignment: .topLeading)
            .overlay {
                ZStack {
                    Path { path in
                        path.move(to: point(Knob.inner - 10))
                        path.addLine(to: point(42))
                    }
                    .stroke(DR.unlit, lineWidth: 1)
                    .opacity(isZoomed ? 1 : 0)
                    // Up to the colours, which have to stay in sight.
                    Hand.blade(from: point(0), to: point(Knob.outer - 23), rootWidth: 9, tipWidth: 3).fill(DR.accent)
                        .opacity(isZoomed ? 0 : 1)
                }
                .animation(reduceMotion ? nil : .easeOut(duration: isZoomed ? 0.18 : 0.3), value: isZoomed)
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    /// On the line of the hand.
    private func point(_ radius: CGFloat) -> CGPoint {
        let point = Knob.point(KnobZoom.needle, radius)
        return CGPoint(x: point.x + Knob.inner - Knob.box, y: point.y + Knob.inner - Knob.box)
    }
}

/// Where the needle is on the knob, and how far the knob is enlarged.
struct KnobZoom: Equatable, Animatable {
    /// Halfway along what shows.
    static let needle = Knob.quarter / 2
    /// Along the rim per day, at rest and enlarged.
    static let spacing: CGFloat = 4.5, largeSpacing: CGFloat = 27

    /// From 0 to 1.
    var amount: CGFloat = 0
    var at = needle
    /// Days between the one picked and the exact spot under the finger.
    var offset = 0.0
    /// How far the year has drawn together, and a ripple of ink has run out over it, both from 0 to 1.
    var breadth = 0.0, ripple = 0.0

    var animatableData: AnimatablePair<AnimatablePair<CGFloat, AnimatablePair<CGFloat, Double>>, AnimatablePair<Double, Double>> {
        get { .init(.init(amount, .init(at, offset)), .init(breadth, ripple)) }
        set {
            (amount, at, offset) = (newValue.first.first, newValue.first.second.first, newValue.first.second.second)
            (breadth, ripple) = (newValue.second.first, newValue.second.second)
        }
    }

    /// A measure on its way from its size at rest to its enlarged one.
    func between(_ small: CGFloat, _ large: CGFloat) -> CGFloat { small + (large - small) * amount }

    var outer: CGFloat { between(Knob.outer, Knob.large) }
    var spacing: CGFloat { between(Self.spacing, Self.largeSpacing) * tightness }
    /// Drawn together, three months show on either side.
    var tightness: CGFloat { 1 - 0.74 * CGFloat(breadth) }

    /// How strongly the ripple is felt so many days from the needle.
    func ripple(at days: Double) -> Double { ripple > 0 && ripple < 1 ? exp(-pow((abs(days) - ripple * 110) / 5, 2)) : 0 }

    /// Where along the rim a day this far from the needle is.
    func at(days: Double) -> CGFloat { at + CGFloat(days) * spacing }
}

/// The drawing of the knob, all but its cap.
private struct KnobScale: View, Animatable {
    @ObservedObject var store: CalendarStore
    let reel: Reel
    var zoom: KnobZoom

    var animatableData: KnobZoom.AnimatableData {
        get { zoom.animatableData }
        set { zoom.animatableData = newValue }
    }

    var body: some View {
        Canvas { context, _ in draw(in: &context) }
            .background {
                Circle().fill(DR.windowFill)
                    .shadow(color: .black.opacity(0.28), radius: 4, x: -1, y: -1)
                    .frame(width: 2 * zoom.outer, height: 2 * zoom.outer)
                    .position(x: Knob.box, y: Knob.box)
            }
    }

    private func draw(in context: inout GraphicsContext) {
        let position = reel.dial + zoom.offset
        let first = Int((position - Double(zoom.at / zoom.spacing)).rounded(.down)) - 1
        let last = first + Int(Knob.quarter / zoom.spacing) + 3
        let today = store.dayIndex(for: store.today)
        let galendar = store.galendar
        let outer = zoom.outer
        // From the edge in: ticks, a full day of colour, names.
        let colour = outer - zoom.between(9, 14)
        let fullDay = zoom.between(16, 90)
        let names = colour - fullDay - 30
        // Day 0 is the first of a week, and so is every seventh.
        let weekend = Set((0..<7).filter { store.calendar.isDateInWeekend(store.date(at: $0)) })
        // Half of what is between two days, and what is added between two weeks.
        let gap = zoom.between(0.3, 0.6) * zoom.tightness, weekGap = zoom.between(0.9, 2.4) * zoom.tightness

        func radial(_ at: CGFloat, from: CGFloat, to: CGFloat, width: CGFloat, _ color: Color) {
            var line = Path()
            line.move(to: Knob.point(at, from))
            line.addLine(to: Knob.point(at, to))
            context.stroke(line, with: .color(color), lineWidth: width)
        }

        for index in first...last where reel.track.range.contains(index) {
            // Drawn together, the year goes on past what was read, and reading it would hold up the ripple.
            let day = zoom.breadth > 0 ? store.dayIfRead(at: index) : store.day(at: index)
            guard day != nil || zoom.breadth > 0 else { continue }
            let date = day?.date ?? store.date(at: index)
            let at = zoom.at(days: Double(index) - position)
            let weekday = ((index % 7) + 7) % 7, isMonday = weekday == 0
            let start = at - zoom.spacing / 2 + gap + (isMonday ? weekGap : 0), end = at + zoom.spacing / 2 - gap - (weekday == 6 ? weekGap : 0)
            func fill(from outer: CGFloat, to inner: CGFloat, _ color: Color) {
                context.fill(Knob.slice(from: start, to: end, inner: inner, outer: outer), with: .color(color))
            }
            fill(from: colour, to: zoom.between(colour - fullDay, names - 26), DR.ink.opacity(weekend.contains(weekday) ? 0.17 : 0.06))
            if let galendar, galendar.isOn {
                let number = galendar.number(of: date), ink = Galendar.strength(galendar.ink(on: number)), wave = zoom.ripple(at: Double(index) - position)
                let inner = colour - fullDay
                if galendar.stroke.map({ !$0.isAway && $0.days.contains(number) }) == true {
                    fill(from: colour, to: names - 26, Galendar.ink.opacity(0.55 * ink))
                }
                if ink > 0 { fill(from: inner, to: inner - zoom.between(4, 8) * (1 + 0.6 * wave), Galendar.ink.opacity(min(1, ink + 0.3 * wave))) }
                if wave > 0.05 { fill(from: colour, to: inner, Galendar.ink.opacity(0.45 * wave)) }
            }
            var radius = colour
            for share in day?.shares ?? [] {
                // Long enough to see, however short.
                let length = max(zoom.between(1.5, 4), fullDay * CGFloat(share.amount))
                fill(from: radius, to: radius - length, share.color.opacity(index < today ? 0.5 : 1))
                radius -= length
            }
            if zoom.amount > 0, index == reel.dialDay {
                fill(from: colour - fullDay - 3, to: names - 26, DR.accentKey.opacity(Double(zoom.amount)))
            }
            let isFirst = store.calendar.component(.day, from: date) == 1
            radial(at, from: outer - zoom.between(isFirst ? 1 : isMonday ? 2.5 : 5, 4), to: outer - zoom.between(8, 11),
                   width: zoom.between(index == today ? 2.5 : isFirst ? 2 : isMonday ? 1.5 : 1.25, 3) * zoom.tightness,
                   index == today ? DR.accent : index < today ? DR.inkSecondary.opacity(0.6) : DR.ink)
            if zoom.amount > 0 { name(date, index, today, at: Knob.point(at, names), in: context) }
        }

        // The month it is in keeps to this side of the hand. The next travels in with its 1st, waits
        // on the other side, and hops across when that is reached.
        let clearance = zoom.between(20, 26)
        func month(_ date: Date, at: CGFloat, isNext: Bool) {
            guard at < Knob.quarter + 20 else { return }
            let isNewYear = isNext && store.calendar.component(.month, from: date) == 1
            let text = isNewYear ? date.formatted(.dateTime.year()) : date.formatted(.dateTime.month(.abbreviated)).lowercased()
            context.draw(Text(text).font(.custom(isNewYear ? "HelveticaNeue-Bold" : "Helvetica Neue", fixedSize: zoom.between(11, 14)))
                .foregroundStyle(DR.ink), at: Knob.point(at, Knob.inner + zoom.between(12, 18)), anchor: .center)
        }
        let date = store.date(at: reel.dialDay)
        month(date, at: zoom.at - clearance, isNext: false)
        if let next = store.calendar.dateInterval(of: .month, for: date)?.end {
            month(next, at: max(zoom.at + clearance, zoom.at(days: Double(store.dayIndex(for: next)) - position)), isNext: true)
        }

        // The hand is on the cap. Enlarged, a short line runs from the day's name to the rim instead.
        if zoom.amount > 0 {
            var context = context
            context.opacity = Double(zoom.amount)
            var line = Path()
            line.move(to: Knob.point(zoom.at, colour - fullDay))
            line.addLine(to: Knob.point(zoom.at, outer))
            context.stroke(line, with: .color(DR.accent), lineWidth: 2)
        }
        var tip = Path()
        tip.addLines([Knob.point(zoom.at - 5, outer), Knob.point(zoom.at, outer - 8), Knob.point(zoom.at + 5, outer)])
        tip.closeSubpath()
        context.fill(tip, with: .color(DR.accent))
    }

    /// Weekday over date.
    private func name(_ date: Date, _ index: Int, _ today: Int, at centre: CGPoint, in context: GraphicsContext) {
        var context = context
        context.opacity = Double(zoom.amount)
        let isPicked = index == reel.dialDay
        let ink = isPicked ? DR.onAccentKey : index == today ? DR.accentInk : index < today ? DR.inkSecondary : DR.ink
        context.draw(Text(date.formatted(.dateTime.weekday(.abbreviated)).lowercased())
            .font(.custom("Helvetica Neue", fixedSize: 12)).foregroundStyle(ink), at: CGPoint(x: centre.x, y: centre.y - 12), anchor: .center)
        context.draw(Text(date.formatted(.dateTime.day()))
            .font(.custom("HelveticaNeue-Bold", fixedSize: 23)).foregroundStyle(ink), at: CGPoint(x: centre.x, y: centre.y + 7), anchor: .center)
    }
}
