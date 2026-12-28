import SwiftUI

/// A day as an upright scale, hours running down: events as bands across it,
/// free time left grey, and an orange needle at now.
struct DayDial: View {
    let day: DayBucket
    let strip: DayStrip
    let calendar: Calendar
    /// Set on today.
    var now: Date?
    /// An event being written, drawn as an empty band.
    var outline: Outline?
    /// From a thin line of bands (0) to the full dial (1).
    var size: Double = 1
    var width = Self.width
    /// Room left of the track. Without enough for lettering, there is none.
    var gutter = Self.lettering

    static let width: CGFloat = 56
    static let lettering: CGFloat = 20

    var body: some View {
        Canvas { context, canvas in
            let trackWidth: CGFloat = 6 + (canvas.width - gutter - 6) * CGFloat(size)
            let track = CGRect(x: canvas.width - trackWidth, y: 0, width: trackWidth, height: canvas.height)
            func y(_ date: Date) -> CGFloat { CGFloat(strip.fraction(date)) * canvas.height }

            var dial = context
            dial.clip(to: Path(roundedRect: track, cornerRadius: 1 + 4 * CGFloat(size)))
            dial.fill(Path(track), with: .color(DR.rule))

            for row in EventRow.rows(for: day.timedEvents) {
                // Overlaps step aside, like the badges they belong to.
                let step = CGFloat(min(row.level, 3)) * trackWidth / 4
                // Kept in view when it is a moment at the very end.
                let top = min(y(row.event.start), canvas.height - 2.5), length = y(row.event.end) - top - 1
                let band = CGRect(x: track.minX + step, y: top, width: trackWidth - step,
                                  height: max(2.5, length))
                let isOver = now.map { row.event.end <= $0 } ?? false
                // A light edge sets bands off from the scale and from each other.
                dial.fill(Path(band.insetBy(dx: -CGFloat(size), dy: -CGFloat(size))), with: .color(DR.key))
                dial.fill(Path(band), with: .color(row.event.color.opacity(isOver ? 0.5 : 1)))
            }

            guard size > 0 else { return }
            context.opacity = size
            if let outline {
                let top = min(y(outline.start), canvas.height - 6)
                let band = CGRect(x: track.minX, y: top, width: trackWidth, height: max(6, y(outline.end) - top))
                let shape = Path(roundedRect: band.insetBy(dx: 1, dy: 1), cornerRadius: 3)
                context.fill(shape, with: .color(DR.key.opacity(0.85)))
                context.stroke(shape, with: .color(outline.color), style: StrokeStyle(lineWidth: 2, dash: [4, 2.5]))
            }
            for tick in gutter < Self.lettering ? [] : strip.ticks {
                let label = Text(ClockTime(tick).hour)
                    .font(.custom("Helvetica Neue", fixedSize: 11)).foregroundStyle(DR.inkSecondary)
                context.draw(label, at: CGPoint(x: track.minX - 5, y: min(max(y(tick), 7), canvas.height - 7)),
                             anchor: .trailing)
            }
            if let now, strip.window.contains(now) {
                var needle = Path()
                needle.addLines([CGPoint(x: track.minX - 5, y: y(now) - 5), CGPoint(x: track.minX + 3, y: y(now)),
                                 CGPoint(x: track.minX - 5, y: y(now) + 5)])
                needle.closeSubpath()
                needle.addRect(CGRect(x: track.minX, y: y(now) - 0.75, width: trackWidth, height: 1.5))
                context.fill(needle, with: .color(DR.accent))
            }
        }
        .frame(width: width)
        .accessibilityHidden(true)
    }
}
