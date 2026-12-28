import SwiftUI

/// The year on a knob, of which a quarter shows in the corner under the thumb: one tick per
/// day round the rim, with the hours of each calendar stacked on it in colour, and a fixed
/// needle at the day on top. Drag to turn, tap to jump. A finger that rests on it gets a lens
/// over the few days around it, and picks the one it points at.
struct YearKnob: View {
    @ObservedObject var store: CalendarStore
    @ObservedObject var reel: Reel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Finger travel per day under the lens: twice as fine as the ticks.
    private static let lensStep: CGFloat = 2 * Lens.spacing

    /// Gesture state, because it also resets when the system cuts a drag short.
    @GestureState private var isTouched = false
    /// Where along the rim the finger took hold, and the position there.
    @State private var grip: (at: CGFloat, position: Double)?
    @State private var isTurning = false
    @State private var lens = Lens()

    var body: some View {
        // The lens bulges out over the page, but only the knob takes touches, and only its rim turns.
        KnobScale(store: store, reel: reel, lens: lens)
            .frame(width: Knob.box, height: Knob.box)
            .contentShape(Knob.Face())
            .gesture(touch)
            .task(id: grip != nil && !isTurning) {
                guard grip != nil, !isTurning else { return }
                try? await Task.sleep(for: .seconds(0.25))
                if !Task.isCancelled { openLens() }
            }
            .onChange(of: isTouched) { _, isTouched in if !isTouched { release() } }
            .accessibilityElement()
            .accessibilityLabel("Year dial")
            .accessibilityHint("Swipe up or down to move a week")
            .accessibilityValue(store.date(at: reel.topDay).formatted(date: .complete, time: .omitted))
            .accessibilityAdjustableAction { direction in
                reel.move(to: Double(reel.topDay + (direction == .increment ? 7 : -7)))
            }
    }

    private var touch: some Gesture {
        DragGesture(minimumDistance: 0)
            .updating($isTouched) { _, isTouched, _ in isTouched = true }
            .onChanged { drag in
                guard Knob.isOnRim(drag.startLocation) else { return }
                let at = Knob.along(drag.location)
                guard let grip else { return grip = (at, reel.position) }
                if reel.isZoomed {
                    point(at: at)
                } else if isTurning {
                    reel.move(to: grip.position - Double((at - grip.at) / Lens.spacing))
                } else if abs(at - grip.at) > 6 {
                    isTurning = true
                    reel.isHeld = true
                    self.grip = (at, reel.position)    // start from here, without a jump
                }
            }
            .onEnded { drag in
                if grip != nil, !isTurning, !reel.isZoomed { reel.move(to: position(under: Knob.along(drag.location)).rounded()) }
                release()    // a quick tap can be over before `isTouched` is seen to change
            }
    }

    private func position(under at: CGFloat) -> Double {
        reel.position + Double((at - Lens.needle) / Lens.spacing)
    }

    private func openLens() {
        guard let at = grip?.at else { return }
        grip = (at, position(under: at))
        reel.isHeld = true
        reel.isZoomed = true
        point(at: at)
        withAnimation(reduceMotion ? nil : .snappy(duration: 0.2)) { lens.zoom = 1 }
    }

    /// The days turn over whole, while the knob turns under the finger.
    private func point(at: CGFloat) {
        guard let grip else { return }
        let target = reel.track.clamp(grip.position + Double((at - grip.at) / Self.lensStep))
        let day = target.rounded()
        if day != reel.position { reel.move(to: day) }
        // Clear of both edges of the screen, where names would be cut off.
        lens.at = min(Knob.quarter * 0.6, max(Knob.quarter * 0.3, at))
        lens.offset = target - day
    }

    private func release() {
        guard grip != nil else { return }
        grip = nil
        isTurning = false
        reel.isHeld = false
        reel.isZoomed = false
        reel.settle(animated: !reduceMotion)
        // Brings the day that was picked up to where the needle lives.
        withAnimation(reduceMotion ? nil : .snappy(duration: 0.3)) { lens = Lens() }
    }
}

/// The knob's measures. Its centre is the corner of the screen, and places on it are given
/// as the way along the rim, clockwise from the bottom edge, and the distance from the centre.
enum Knob {
    /// Room for the cap, then the rim.
    static let inner: CGFloat = 94, outer: CGFloat = 142
    /// The square it is drawn in, with room for the lens.
    static let box: CGFloat = 290
    /// Where on the rim distances along it are measured.
    private static let gauge: CGFloat = 120
    /// The way along what shows of it.
    static let quarter = gauge * .pi / 2

    static func point(_ at: CGFloat, _ radius: CGFloat) -> CGPoint {
        CGPoint(x: box - radius * cos(at / gauge), y: box - radius * sin(at / gauge))
    }

    static func along(_ point: CGPoint) -> CGFloat {
        min(quarter, max(0, atan2(box - point.y, box - point.x) * gauge))
    }

    static func isOnRim(_ point: CGPoint) -> Bool { hypot(box - point.x, box - point.y) >= inner }

    /// All of it, a little wider than it looks. The cap too, or touches would go through it.
    struct Face: Shape {
        func path(in rect: CGRect) -> Path {
            Path { path in
                let centre = CGPoint(x: rect.maxX, y: rect.maxY)
                path.addArc(center: centre, radius: outer + 10, startAngle: .degrees(180), endAngle: .degrees(270), clockwise: false)
                path.addLine(to: centre)
                path.closeSubpath()
            }
        }
    }
}

/// Where the needle is on the knob, and how far the days around it are magnified.
struct Lens: Equatable, Animatable {
    /// Halfway along what shows.
    static let needle = Knob.quarter / 2
    /// Points per day, away from the lens.
    static let spacing: CGFloat = 4.5
    /// How far it sticks out, to clear the finger.
    static let bulge: CGFloat = 124

    var zoom: CGFloat = 0
    var at = needle
    /// Days between the one picked and the exact spot under the finger.
    var offset = 0.0

    var animatableData: AnimatablePair<CGFloat, AnimatablePair<CGFloat, Double>> {
        get { .init(zoom, .init(at, offset)) }
        set { (zoom, at, offset) = (newValue.first, newValue.second.first, newValue.second.second) }
    }

    /// Where along the rim a day this far from the needle is. Those near it are spread out,
    /// and the rest make room.
    func at(days: Double) -> CGFloat {
        at + CGFloat(days) * Self.spacing + 70 * zoom * CGFloat(tanh(days / 2.5))
    }

    /// 1 for the day at the needle, falling to nothing about four days away.
    func magnification(days: Double) -> CGFloat {
        zoom * CGFloat(1 - pow(tanh(days / 2.5), 2))
    }

    /// How far out the rim is there.
    func rim(at place: CGFloat) -> CGFloat {
        let distance = min(1, abs(place - at) / 80)
        return Knob.outer + Self.bulge * zoom * pow(cos(distance * .pi / 2), 2)
    }
}

/// The drawing of the knob.
private struct KnobScale: View, Animatable {
    @ObservedObject var store: CalendarStore
    @ObservedObject var reel: Reel
    var lens: Lens

    var animatableData: Lens.AnimatableData {
        get { lens.animatableData }
        set { lens.animatableData = newValue }
    }

    var body: some View {
        Canvas { context, _ in draw(in: &context) }
            .background {
                Casing(lens: lens).fill(DR.windowFill)
                    .shadow(color: .black.opacity(0.28), radius: 4, x: -1, y: -1)
            }
            .overlay(alignment: .bottomTrailing) {
                // The cap, a step up from the scale.
                Circle().fill(DR.key)
                    .shadow(color: .black.opacity(0.3), radius: 2, x: -0.5, y: -0.5)
                    .frame(width: 2 * Knob.inner, height: 2 * Knob.inner)
                    .offset(x: Knob.inner, y: Knob.inner)
                    .frame(width: Knob.inner, height: Knob.inner, alignment: .bottomTrailing)
            }
    }

    private struct Casing: Shape {
        let lens: Lens

        func path(in rect: CGRect) -> Path {
            Path { path in
                path.move(to: CGPoint(x: rect.maxX, y: rect.maxY))
                for at in stride(from: 0, through: Knob.quarter, by: Knob.quarter / 90) {
                    path.addLine(to: Knob.point(at, lens.rim(at: at)))
                }
                path.closeSubpath()
            }
        }
    }

    private func draw(in context: inout GraphicsContext) {
        let position = reel.position + lens.offset
        let first = Int((position - Double(lens.at / Lens.spacing)).rounded(.down)) - 2
        let last = first + Int(Knob.quarter / Lens.spacing) + 5
        let today = store.dayIndex(for: store.today)

        func radial(_ at: CGFloat, from: CGFloat, to: CGFloat, width: CGFloat, _ color: Color) {
            var line = Path()
            line.move(to: Knob.point(at, from))
            line.addLine(to: Knob.point(at, to))
            context.stroke(line, with: .color(color), lineWidth: width)
        }

        for index in first...last where reel.track.range.contains(index) {
            guard let day = store.day(at: index) else { continue }
            let days = Double(index) - position
            let at = lens.at(days: days)
            let near = lens.magnification(days: days)
            let rim = lens.rim(at: at)
            var radius = rim - 9
            for share in day.shares {
                // Long enough to see, however short.
                let length = max(1.5, (14 + 18 * near) * CGFloat(share.amount))
                radial(at, from: radius, to: radius - length, width: 3 + 8 * near,
                       share.color.opacity(index < today ? 0.5 : 1))
                radius -= length
            }
            radial(at, from: rim - 4, to: rim - 8, width: index == today ? 2.5 : 1.25,
                   index == today ? DR.accent : index < today ? DR.inkSecondary.opacity(0.6) : DR.ink)

            if near > 0.12, index != reel.topDay {
                var faded = context
                faded.opacity = min(1, near * 2)
                faded.draw(Text(dayName(day.date))
                    .font(.custom(isFirst(day.date) ? "HelveticaNeue-Bold" : "Helvetica Neue", fixedSize: 9 + 6 * near))
                    .foregroundStyle(index == today ? DR.accentInk : index < today ? DR.inkSecondary : DR.ink),
                           at: Knob.point(at, nameRadius(near, rim)), anchor: .center)
            }
            guard isFirst(day.date), near < 0.12 else { continue }
            let isJanuary = store.calendar.component(.month, from: day.date) == 1
            let name = isJanuary ? day.date.formatted(.dateTime.year())
                : day.date.formatted(.dateTime.month(.abbreviated)).lowercased()
            context.draw(Text(name).font(.custom(isJanuary ? "HelveticaNeue-Bold" : "Helvetica Neue", fixedSize: 11))
                .foregroundStyle(DR.ink), at: Knob.point(at, Knob.inner + 12), anchor: .center)
        }

        let rim = lens.rim(at: lens.at)
        radial(lens.at, from: Knob.inner, to: rim, width: 1.5, DR.accent)
        var tip = Path()
        tip.addLines([Knob.point(lens.at - 5, rim), Knob.point(lens.at, rim - 8), Knob.point(lens.at + 5, rim)])
        tip.closeSubpath()
        context.fill(tip, with: .color(DR.accent))

        // The day picked, on a key that stays put while the others pass under it.
        guard lens.zoom > 0 else { return }
        context.opacity = lens.zoom
        let name = context.resolve(Text(dayName(store.date(at: reel.topDay)))
            .font(.custom("HelveticaNeue-Bold", fixedSize: 16)).foregroundStyle(DR.onAccentKey))
        let width = name.measure(in: CGSize(width: Knob.box, height: Knob.box)).width + 14
        let centre = Knob.point(lens.at, nameRadius(lens.zoom, rim))
        let key = CGRect(x: centre.x - width / 2, y: centre.y - 14, width: width, height: 28)
        context.fill(Path(roundedRect: key, cornerRadius: 5), with: .color(DR.accentKey))
        context.draw(name, at: centre, anchor: .center)
    }

    /// Names are centred here, leaving room for a full day of colour.
    private func nameRadius(_ near: CGFloat, _ rim: CGFloat) -> CGFloat { rim - 9 - (14 + 18 * near) - 26 }

    private func isFirst(_ date: Date) -> Bool { store.calendar.component(.day, from: date) == 1 }

    /// "Wed 30", and "Fri 1 Jan" where a month starts.
    private func dayName(_ date: Date) -> String {
        let format = Date.FormatStyle.dateTime.weekday(.abbreviated).day()
        return date.formatted(isFirst(date) ? format.month(.abbreviated) : format)
    }
}
