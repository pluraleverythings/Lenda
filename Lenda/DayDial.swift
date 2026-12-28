import SwiftUI

/// A day as an upright scale, hours running down: the sky behind it, events as bands
/// across it, and an orange needle at now.
struct DayDial: View {
    let day: DayBucket
    let strip: DayStrip
    let calendar: Calendar
    /// Set on today.
    var now: Date?
    /// From a thin line of bands (0) to the full dial (1).
    var size: Double = 1

    /// Hour lettering and the widest track.
    static let width: CGFloat = 56
    private static let trackWidth: CGFloat = 36

    var body: some View {
        Canvas { context, canvas in
            let trackWidth: CGFloat = 6 + (Self.trackWidth - 6) * CGFloat(size)
            let track = CGRect(x: canvas.width - trackWidth, y: 0, width: trackWidth, height: canvas.height)
            func y(_ date: Date) -> CGFloat { CGFloat(strip.fraction(date)) * canvas.height }

            var dial = context
            dial.clip(to: Path(roundedRect: track, cornerRadius: 1 + 4 * CGFloat(size)))
            dial.fill(Path(track), with: .color(DR.rule))
            if size > 0 {
                dial.opacity = size
                dial.fill(Path(track), with: .linearGradient(
                    Sky.gradient(over: strip.window, endsDay: strip.window.end >= day.interval.end, calendar),
                    startPoint: track.origin, endPoint: CGPoint(x: track.minX, y: track.maxY)))
                dial.opacity = 1
            }

            for row in EventRow.rows(for: day.timedEvents) {
                // Overlaps step aside, like the badges they belong to.
                let step = CGFloat(min(row.level, 3)) * trackWidth / 4
                // Kept in view when it is a moment at the very end.
                let top = min(y(row.event.start), canvas.height - 2.5), length = y(row.event.end) - top - 1
                let band = CGRect(x: track.minX + step, y: top, width: trackWidth - step,
                                  height: max(2.5, length))
                let isOver = now.map { row.event.end <= $0 } ?? false
                // A light edge sets bands off from the sky and from each other.
                dial.fill(Path(band.insetBy(dx: -CGFloat(size), dy: -CGFloat(size))), with: .color(DR.key))
                dial.fill(Path(band), with: .color(row.event.color.opacity(isOver ? 0.5 : 1)))
            }

            guard size > 0 else { return }
            context.opacity = size
            for tick in strip.ticks {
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
                needle.addRect(CGRect(x: track.minX, y: y(now) - 1, width: trackWidth, height: 2))
                context.fill(needle, with: .color(DR.accent))
            }
        }
        .frame(width: Self.width)
        .accessibilityHidden(true)
    }
}

/// The colour of the sky by the clock: night, dawn, day, dusk. An impression, not an
/// almanac: it doesn't know where you are.
enum Sky {
    private static let hours: [(hour: Double, color: Color)] = [
        (0, rgb(0x1B2136)), (5, rgb(0x2E3557)), (6.5, rgb(0xB9788A)), (7.5, rgb(0xEDBE94)), (9.5, rgb(0xC3DCE6)),
        (15.5, rgb(0xB4D3E3)), (17.5, rgb(0xEBC08E)), (19, rgb(0xC5776F)), (20.5, rgb(0x4B4570)), (22, rgb(0x232A45)),
        (24, rgb(0x1B2136)),
    ]

    static func gradient(over window: DateInterval, endsDay: Bool, _ calendar: Calendar) -> Gradient {
        let first = clock(window.start, calendar)
        // The next day starts at 0, or even at 1 when the clocks change.
        let last = endsDay ? 24 : clock(window.end, calendar)
        let inside = hours.filter { $0.hour > first && $0.hour < last }
        return Gradient(stops: ([(first, color(at: first))] + inside + [(last, color(at: last))]).map {
            Gradient.Stop(color: $0.1, location: ($0.0 - first) / (last - first))
        })
    }

    private static func clock(_ date: Date, _ calendar: Calendar) -> Double {
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        return Double(parts.hour ?? 0) + Double(parts.minute ?? 0) / 60
    }

    /// The nearest named colour; windows start and end on whole hours, so it's never far.
    private static func color(at hour: Double) -> Color {
        hours.min { abs($0.hour - hour) < abs($1.hour - hour) }?.color ?? .clear
    }

    private static func rgb(_ hex: UInt32) -> Color {
        Color(red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
}
