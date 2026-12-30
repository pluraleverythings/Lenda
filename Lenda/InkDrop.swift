import SwiftUI

/// A period on its day: a drop, full on a day that was logged, and otherwise filled as far as one is
/// likely, in the shade of red that the day has on the knob. No words, because others may look at the
/// page too. Those are in its details.
struct InkDrop: View {
    /// From 0 to 1.
    let level: Double

    var body: some View {
        Canvas { context, size in Self.draw(level, in: CGRect(origin: .zero, size: size), context) }
            .aspectRatio(Self.width, contentMode: .fit)
            .accessibilityHidden(true)
    }

    /// Of its height.
    private static let width: CGFloat = 0.72

    /// In the middle of a place, as high as that is.
    static func draw(_ level: Double, in place: CGRect, _ context: GraphicsContext) {
        let line = place.height * 0.09
        let drop = CGRect(x: place.midX - place.height * width / 2, y: place.minY, width: place.height * width, height: place.height).insetBy(dx: line / 2, dy: line / 2)
        let shape = shape(in: drop)
        let red = Galendar.ink.opacity(level > 0 ? Galendar.strength(level) : 0.6)
        // Filled inside the outline, or the two would add up to a darker red where they meet.
        var inside = context
        inside.clip(to: shape.subtracting(shape.strokedPath(StrokeStyle(lineWidth: line))))
        let height = drop.height * CGFloat(level)
        inside.fill(Path(CGRect(x: drop.minX, y: drop.maxY - height, width: drop.width, height: height)), with: .color(red))
        context.stroke(shape, with: .color(red), lineWidth: line)
    }

    private static func shape(in rect: CGRect) -> Path {
        let radius = rect.width / 2, centre = CGPoint(x: rect.midX, y: rect.maxY - radius)
        return Path { path in
            path.move(to: CGPoint(x: rect.midX, y: rect.minY))
            path.addQuadCurve(to: CGPoint(x: rect.maxX, y: centre.y), control: CGPoint(x: rect.maxX, y: centre.y - radius))
            path.addArc(center: centre, radius: radius, startAngle: .zero, endAngle: .degrees(180), clockwise: false)
            path.addQuadCurve(to: CGPoint(x: rect.midX, y: rect.minY), control: CGPoint(x: rect.minX, y: centre.y - radius))
            path.closeSubpath()
        }
    }
}
