import SwiftUI

/// The year as an upright radio dial, down the side of the days: one tick per day, with
/// the hours of each calendar stacked on it in colour, and a fixed needle at the day on top.
/// Drag to tune, tap to jump. A finger that rests on it gets a lens over the few days around
/// it, and picks the one it points at.
struct YearDial: View {
    @ObservedObject var store: CalendarStore
    @ObservedObject var reel: Reel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let width: CGFloat = 54
    /// Finger travel per day under the lens: twice as fine as the ticks.
    private static let lensStep: CGFloat = 14

    /// Gesture state, because it also resets when the system cuts a drag short.
    @GestureState private var isTouched = false
    /// Where the finger took hold, and the position there.
    @State private var grip: (y: CGFloat, position: Double)?
    @State private var isTuning = false
    @State private var lens = Lens()

    var body: some View {
        Color.clear
            .frame(width: Self.width)
            .contentShape(Rectangle())
            .overlay(alignment: .leading) {
                // The lens bulges out over the days, but only the dial itself takes touches.
                YearScale(store: store, reel: reel, lens: lens)
                    .frame(width: Self.width + Lens.bulge)
                    .allowsHitTesting(false)
            }
            .gesture(touch)
            .task(id: grip != nil && !isTuning) {
                guard grip != nil, !isTuning else { return }
                try? await Task.sleep(for: .seconds(0.25))
                if !Task.isCancelled { openLens() }
            }
            .onChange(of: isTouched) { _, isTouched in if !isTouched { release() } }
            .onDisappear { release() }    // the week can take its place under a finger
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
                let y = drag.location.y
                guard let grip else { return grip = (y, reel.position) }
                if reel.isZoomed {
                    point(at: y)
                } else if isTuning {
                    reel.move(to: grip.position - Double((y - grip.y) / Lens.spacing))
                } else if abs(y - grip.y) > 6 {
                    isTuning = true
                    reel.isHeld = true
                    self.grip = (y, reel.position)    // start from here, without a jump
                }
            }
            .onEnded { drag in
                if !isTuning, !reel.isZoomed { reel.move(to: position(under: drag.location.y).rounded()) }
                release()    // a quick tap can be over before `isTouched` is seen to change
            }
    }

    private func position(under y: CGFloat) -> Double {
        reel.position + Double((y - Lens.needleY) / Lens.spacing)
    }

    private func openLens() {
        guard let y = grip?.y else { return }
        grip = (y, position(under: y))
        reel.isHeld = true
        reel.isZoomed = true
        point(at: y)
        withAnimation(reduceMotion ? nil : .snappy(duration: 0.2)) { lens.zoom = 1 }
    }

    /// The days turn over whole, while the dial slides under the finger.
    private func point(at y: CGFloat) {
        guard let grip else { return }
        let target = reel.track.clamp(grip.position + Double((y - grip.y) / Self.lensStep))
        let day = target.rounded()
        if day != reel.position { reel.move(to: day) }
        lens.y = max(20, y)
        lens.offset = target - day
    }

    private func release() {
        guard grip != nil else { return }
        grip = nil
        isTuning = false
        reel.isHeld = false
        reel.isZoomed = false
        reel.settle(animated: !reduceMotion)
        // Brings the day that was picked up to where the needle lives.
        withAnimation(reduceMotion ? nil : .snappy(duration: 0.3)) { lens = Lens() }
    }
}

/// Where the needle is on the dial, and how far the days around it are magnified.
struct Lens: Equatable, Animatable {
    /// Level with the date of the day on top.
    static let needleY: CGFloat = 38
    /// Points per day, away from the lens.
    static let spacing: CGFloat = 7
    /// How far it sticks out, to clear the finger.
    static let bulge: CGFloat = 122

    var zoom: CGFloat = 0
    var y = needleY
    /// Days between the one picked and the exact spot under the finger.
    var offset = 0.0

    var animatableData: AnimatablePair<CGFloat, AnimatablePair<CGFloat, Double>> {
        get { .init(zoom, .init(y, offset)) }
        set { (zoom, y, offset) = (newValue.first, newValue.second.first, newValue.second.second) }
    }

    /// Height on the dial of a day this far from the needle. Those near it are spread out,
    /// and the rest make room.
    func y(days: Double) -> CGFloat {
        y + CGFloat(days) * Self.spacing + 50 * zoom * CGFloat(tanh(days / 2.5))
    }

    /// 1 for the day at the needle, falling to nothing about four days away.
    func magnification(days: Double) -> CGFloat {
        zoom * CGFloat(1 - pow(tanh(days / 2.5), 2))
    }

    /// The right edge of the dial at a height.
    func edge(at height: CGFloat) -> CGFloat {
        let distance = min(1, abs(height - y) / 100)
        return YearDial.width + Self.bulge * zoom * pow(cos(distance * .pi / 2), 2)
    }
}

/// The drawing of the dial.
private struct YearScale: View, Animatable {
    @ObservedObject var store: CalendarStore
    @ObservedObject var reel: Reel
    var lens: Lens

    var animatableData: Lens.AnimatableData {
        get { lens.animatableData }
        set { lens.animatableData = newValue }
    }

    var body: some View {
        Canvas { context, size in draw(in: &context, size: size) }
            .background {
                Casing(lens: lens).fill(DR.windowFill)
                    .shadow(color: .black.opacity(0.3 * lens.zoom), radius: 5, x: 2)
            }
    }

    private struct Casing: Shape {
        let lens: Lens

        func path(in rect: CGRect) -> Path {
            Path { path in
                path.move(to: .zero)
                for y in stride(from: 0, to: rect.height, by: 2) { path.addLine(to: CGPoint(x: lens.edge(at: y), y: y)) }
                path.addLine(to: CGPoint(x: lens.edge(at: rect.height), y: rect.height))
                path.addLine(to: CGPoint(x: 0, y: rect.height))
                path.closeSubpath()
            }
        }
    }

    private func draw(in context: inout GraphicsContext, size: CGSize) {
        let position = reel.position + lens.offset
        let first = Int((position - Double(lens.y / Lens.spacing)).rounded(.down)) - 2
        let last = first + Int(size.height / Lens.spacing) + 5
        let today = store.dayIndex(for: store.today)
        for index in first...last where reel.track.range.contains(index) {
            guard let day = store.day(at: index) else { continue }
            let days = Double(index) - position
            let y = lens.y(days: days)
            let near = lens.magnification(days: days)
            let edge = lens.edge(at: y)
            var x = edge - 8
            let height = 3.5 + 8.5 * near
            for share in day.shares {
                // Wide enough to see, however short.
                let width = max(1.5, (16 + 20 * near) * CGFloat(share.amount))
                context.fill(Path(CGRect(x: x - width, y: y - height / 2, width: width, height: height)),
                             with: .color(share.color.opacity(index < today ? 0.5 : 1)))
                x -= width
            }
            var tick = Path()
            tick.move(to: CGPoint(x: edge - 4, y: y))
            tick.addLine(to: CGPoint(x: edge - 8, y: y))
            context.stroke(tick, with: .color(index == today ? DR.accent : index < today ? DR.inkSecondary.opacity(0.6) : DR.ink),
                           lineWidth: index == today ? 2.5 : 1.25)

            if near > 0.12, index != reel.topDay {
                var faded = context
                faded.opacity = min(1, near * 2)
                faded.draw(Text(dayName(day.date))
                    .font(.custom(isFirst(day.date) ? "HelveticaNeue-Bold" : "Helvetica Neue", fixedSize: 9 + 6 * near))
                    .foregroundStyle(index == today ? DR.accentInk : index < today ? DR.inkSecondary : DR.ink),
                           at: CGPoint(x: nameEdge(near, edge), y: y), anchor: .trailing)
            }
            guard isFirst(day.date), near < 0.12 else { continue }
            let isJanuary = store.calendar.component(.month, from: day.date) == 1
            let name = isJanuary ? day.date.formatted(.dateTime.year())
                : day.date.formatted(.dateTime.month(.abbreviated)).lowercased()
            context.draw(Text(name).font(.custom(isJanuary ? "HelveticaNeue-Bold" : "Helvetica Neue", fixedSize: 11))
                .foregroundStyle(DR.ink), at: CGPoint(x: 5, y: y), anchor: .leading)
        }

        let edge = lens.edge(at: lens.y)
        var needle = Path()
        needle.addLines([CGPoint(x: edge, y: lens.y - 5), CGPoint(x: edge - 7, y: lens.y),
                         CGPoint(x: edge, y: lens.y + 5)])
        needle.closeSubpath()
        needle.addRect(CGRect(x: 0, y: lens.y - 0.75, width: edge, height: 1.5))
        context.fill(needle, with: .color(DR.accent))

        // The day picked, on a key that stays put while the others pass under it.
        guard lens.zoom > 0 else { return }
        context.opacity = lens.zoom
        let name = context.resolve(Text(dayName(store.date(at: reel.topDay)))
            .font(.custom("HelveticaNeue-Bold", fixedSize: 16)).foregroundStyle(DR.onAccentKey))
        let width = name.measure(in: size).width + 14
        let key = CGRect(x: nameEdge(lens.zoom, edge) + 7 - width, y: lens.y - 14, width: width, height: 28)
        context.fill(Path(roundedRect: key, cornerRadius: 5), with: .color(DR.accentKey))
        context.draw(name, at: CGPoint(x: key.midX, y: lens.y), anchor: .center)
    }

    /// Where names end, leaving room for a full day of colour.
    private func nameEdge(_ near: CGFloat, _ edge: CGFloat) -> CGFloat { edge - 8 - (16 + 20 * near) - 10 }

    private func isFirst(_ date: Date) -> Bool { store.calendar.component(.day, from: date) == 1 }

    /// "Wed 30", and "Fri 1 Jan" where a month starts.
    private func dayName(_ date: Date) -> String {
        let format = Date.FormatStyle.dateTime.weekday(.abbreviated).day()
        return date.formatted(isFirst(date) ? format.month(.abbreviated) : format)
    }
}
