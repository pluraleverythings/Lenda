import SwiftUI

/// A day as an upright scale, hours running down: events as bands across it,
/// free time left grey with a line at each hour. What is spent is pale; `NowHand` goes over it.
struct DayDial: View {
    let day: DayBucket
    let strip: DayStrip
    let calendar: Calendar
    /// What is before this is spent, on any day.
    let now: Date
    /// An event being written, drawn as an empty band.
    var outline: Outline?
    /// From a thin line of bands (0) to the full dial (1).
    var size: Double = 1
    var width = Self.width
    /// Room left of the track. Without enough for lettering, there is none.
    var gutter = Self.lettering
    /// What to report the outline's place as.
    var place = CalendarStore.Place.day

    static let width: CGFloat = 56
    static let lettering: CGFloat = 20

    @Environment(\.colorSchemeContrast) private var contrast

    /// The scale across, at a given size.
    static func track(_ size: Double) -> ClosedRange<CGFloat> { width - 6 - (width - lettering - 6) * CGFloat(size)...width }

    var body: some View {
        Canvas { context, canvas in
            let trackWidth: CGFloat = 6 + (canvas.width - gutter - 6) * CGFloat(size)
            let track = CGRect(x: canvas.width - trackWidth, y: 0, width: trackWidth, height: canvas.height)
            func y(_ date: Date) -> CGFloat { CGFloat(strip.fraction(date)) * canvas.height }

            var dial = context
            dial.clip(to: Path(roundedRect: track, cornerRadius: 1 + 4 * CGFloat(size)))
            // On the thin line there is less of it to see.
            let pale = contrast == .increased ? 0.6 : 0.6 - 0.25 * size, solid = contrast == .increased ? 1 : 1 - 0.15 * size
            dial.fill(Path(track), with: .color(DR.rule.opacity(pale)))
            var open = dial
            open.clip(to: Path(CGRect(x: 0, y: y(now), width: canvas.width, height: canvas.height)))
            open.fill(Path(track), with: .color(DR.rule.opacity(solid)))

            if size > 0 {
                // Through to the dial before, if there is one, so that a row of them is one grid.
                let left = gutter < Self.lettering ? 0 : track.minX
                for hour in stride(from: strip.window.start.addingTimeInterval(3600), to: strip.window.end, by: 3600) {
                    let line = CGRect(x: left, y: y(hour) - 0.5, width: canvas.width - left, height: 1)
                    context.fill(Path(line), with: .color(DR.inkSecondary.opacity(strip.ticks.contains(hour) ? 0.55 : 0.22).opacity(size)))
                }
            }

            for (event, band) in Self.bands(of: day, on: strip, in: track) {
                let isOver = event.end <= now
                // A light edge sets bands off from the scale and from each other.
                dial.fill(Path(band.insetBy(dx: -CGFloat(size), dy: -CGFloat(size))), with: .color(DR.key))
                dial.fill(Path(band), with: .color(event.color.opacity(isOver ? 0.5 : 1)))
            }

            guard size > 0 else { return }
            context.opacity = size
            if let outline {
                let band = band(of: outline, in: track)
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
        }
        .overlay {
            if let outline, outline.start >= day.interval.start, outline.start < day.interval.end {
                GeometryReader { proxy in
                    let track = CGRect(x: gutter, y: 0, width: proxy.size.width - gutter, height: proxy.size.height)
                    let band = band(of: outline, in: track)
                    PlaceMark(place: place).frame(width: band.width, height: band.height).offset(x: band.minX, y: band.minY)
                }
            }
        }
        .frame(width: width)
        .accessibilityHidden(true)
    }

    private func band(of outline: Outline, in track: CGRect) -> CGRect {
        let top = min(CGFloat(strip.fraction(outline.start)) * track.height, track.height - 6)
        return CGRect(x: track.minX, y: top, width: track.width, height: max(6, CGFloat(strip.fraction(outline.end)) * track.height - top))
    }

    /// Where the day's events go on a track, the ones on top last.
    static func bands(of day: DayBucket, on strip: DayStrip, in track: CGRect) -> [(event: DayEvent, band: CGRect)] {
        EventRow.rows(for: day.timedEvents).map { row in
            // Overlaps step aside, like the badges they belong to.
            let step = CGFloat(min(row.level, 3)) * track.width / 4
            // Kept in view when it is a moment at the very end.
            let top = min(CGFloat(strip.fraction(row.event.start)) * track.height, track.height - 2.5)
            let length = CGFloat(strip.fraction(row.event.end)) * track.height - top - 1
            return (row.event, CGRect(x: track.minX + step, y: track.minY + top, width: track.width - step, height: max(2.5, length)))
        }
    }
}

/// Tells the store where on the screen it is. Shows nothing, and lets touches through.
struct PlaceMark: View {
    let place: CalendarStore.Place
    @EnvironmentObject private var store: CalendarStore

    var body: some View {
        Color.clear.onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { store.places[place] = $0 }
            .allowsHitTesting(false)
    }
}
