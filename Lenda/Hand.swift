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

/// The hand on a day's dial, at now. In a view of its own, because it alone moves.
struct NowHand: View, Animatable {
    /// How far down the dial, from 0 to 1.
    var place: Double
    /// From its left edge to its right one.
    let track: ClosedRange<CGFloat>
    var width: CGFloat = 5
    /// Where to carry on to, if anywhere.
    var marker: CGPoint?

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
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
