import SwiftUI

/// The hand the app is named after: a tapered blade with square ends, whose narrow end reads
/// the scale. The knob, the dials and the icon all have the same one.
enum Hand {
    static func blade(from root: CGPoint, to tip: CGPoint, rootWidth: CGFloat, tipWidth: CGFloat) -> Path {
        let length = hypot(tip.x - root.x, tip.y - root.y)
        let side = CGVector(dx: (root.y - tip.y) / length / 2, dy: (tip.x - root.x) / length / 2)
        func corner(_ end: CGPoint, _ width: CGFloat) -> CGPoint { CGPoint(x: end.x + side.dx * width, y: end.y + side.dy * width) }
        return Path { path in
            path.addLines([corner(root, rootWidth), corner(tip, tipWidth), corner(tip, -tipWidth), corner(root, -rootWidth)])
            path.closeSubpath()
        }
    }
}

/// The hand on a day's dial, at now. When the app is opened again it travels there from where
/// it was last seen, over the part of the day that has gone by since.
struct NowHand: View {
    let now: Date
    /// How far down the dial a time is, from 0 to 1.
    let place: (Date) -> Double
    let track: ClosedRange<CGFloat>
    var width: CGFloat = 5
    /// Where to carry on to, if anywhere.
    var marker: CGPoint?

    @EnvironmentObject private var store: CalendarStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var lag = 0.0

    var body: some View {
        MovingHand(place: place(now) + lag, track: track, width: width, marker: marker)
            .onChange(of: store.lastLook, initial: true) { _, last in
                guard let last, !reduceMotion else { return }
                let way = place(last) - place(now)
                lag = way
                Task {
                    try? await Task.sleep(for: .milliseconds(250))    // drawn there first
                    withAnimation(.spring(duration: 0.7, bounce: 0.15)) { lag = 0 } completion: {
                        if abs(way) > 0.03 { UIImpactFeedbackGenerator(style: .light).impactOccurred(intensity: 0.7) }
                    }
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// In a view of its own, so that nothing else is drawn again on the way.
private struct MovingHand: View, Animatable {
    /// How far down the dial, from 0 to 1.
    var place: Double
    /// From its left edge to its right one.
    let track: ClosedRange<CGFloat>
    let width: CGFloat
    let marker: CGPoint?

    var animatableData: Double {
        get { place }
        set { place = newValue }
    }

    var body: some View {
        Canvas { context, size in
            // Whole at either end of the dial too.
            let y = min(max(CGFloat(place) * size.height, width / 2), size.height - width / 2)
            let root = CGPoint(x: track.upperBound, y: y)
            if let marker {
                let middle = (root.x + marker.x) / 2
                var line = Path()
                line.move(to: root)
                line.addCurve(to: marker, control1: CGPoint(x: middle, y: y), control2: CGPoint(x: middle, y: marker.y))
                context.stroke(line, with: .color(DR.accent), lineWidth: 1.5)
            }
            let blade = Hand.blade(from: root, to: CGPoint(x: track.lowerBound - 5, y: y), rootWidth: width, tipWidth: 1.5)
            // A light edge, or it would be lost on an event of its own colour.
            var dial = context
            dial.clip(to: Path(CGRect(x: track.lowerBound, y: 0, width: track.upperBound - track.lowerBound, height: size.height)))
            dial.stroke(blade, with: .color(DR.key), lineWidth: 2)
            context.fill(blade, with: .color(DR.accent))
        }
    }
}
