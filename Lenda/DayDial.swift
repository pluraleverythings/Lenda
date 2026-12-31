import SwiftUI

/// A day as an upright scale, hours running down: events as bands across it,
/// free time left grey with a line at each hour. What is spent is pale; `NowHand` goes over it.
struct DayDial: View, Equatable {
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
    /// To write on the bands what they are, where that fits.
    var titleSize: CGFloat?
    /// What to report the outline's place as.
    var place = CalendarStore.Place.day

    static let width: CGFloat = 56
    static let lettering: CGFloat = 20

    @Environment(\.colorSchemeContrast) private var contrast

    /// For a week, which has many at a time and most of them the same as before.
    nonisolated static func == (a: Self, b: Self) -> Bool {
        a.day == b.day && a.strip == b.strip && a.calendar == b.calendar && a.now == b.now && a.outline == b.outline && a.size == b.size
            && a.width == b.width && a.gutter == b.gutter && a.titleSize == b.titleSize && a.place == b.place
    }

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
            func ground(_ room: CGRect) {
                dial.fill(Path(room), with: .color(DR.rule.opacity(pale)))
                let open = room.intersection(CGRect(x: 0, y: y(now), width: canvas.width, height: canvas.height))
                if !open.isEmpty { dial.fill(Path(open), with: .color(DR.rule.opacity(solid))) }
            }
            ground(track)

            if size > 0 {
                // Through to the dial before, if there is one, so that a row of them is one grid.
                let left = gutter < Self.lettering ? 0 : track.minX
                for hour in stride(from: strip.window.start.addingTimeInterval(3600), to: strip.window.end, by: 3600) {
                    let line = CGRect(x: left, y: y(hour) - 0.5, width: canvas.width - left, height: 1)
                    context.fill(Path(line), with: .color(DR.inkSecondary.opacity(strip.ticks.contains(hour) ? 0.55 : 0.22).opacity(size)))
                }
            }

            let bands = Self.bands(of: day, on: strip, in: track)
            for (event, band) in bands {
                let isOver = event.isOver(at: now)
                // A gap sets bands off from each other. What was declined hides nothing.
                if !event.isDeclined {
                    let room = band.insetBy(dx: -CGFloat(size), dy: -CGFloat(size))
                    dial.blendMode = .clear
                    dial.fill(Path(room), with: .color(.black))
                    dial.blendMode = .normal
                    ground(room.intersection(track))
                }
                dial.fill(band, as: event, isOver: isOver)
            }

            if let titleSize {
                let ground = DR.key.resolve(in: context.environment)
                let solid = bands.filter { !$0.event.isDeclined }
                // Declined, one is only named where nothing else is.
                let declined = bands.filter { one in one.event.isDeclined && !bands.contains { $0.event.id != one.event.id && $0.band.intersects(one.band) } }
                for (event, room) in Array(zip(solid.map(\.event), Self.clear(solid.map(\.band)))) + declined.map({ ($0.event, $0.band) }) {
                    let color = event.color.resolve(in: context.environment), isOver = event.isOver(at: now)
                    let ink = event.isDeclined || (event.isUnsure && isOver) ? DR.inkSecondary : event.isUnsure ? DR.ink
                        : DR.lettering(on: isOver ? color.halfway(to: ground) : color)
                    dial.write(event.title, titleSize, in: room, margin: room.width < 40 ? 3 : 4, ink, isCrossedOut: event.isDeclined)
                }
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

extension DayDial {
    /// What can be seen of each band down to the first one that lies over it.
    static func clear(_ bands: [CGRect]) -> [CGRect] {
        bands.enumerated().map { index, band in
            let end = bands[(index + 1)...].filter { $0.minY < band.maxY && $0.maxY > band.minY }.map(\.minY).min() ?? band.maxY
            return CGRect(x: band.minX, y: band.minY, width: band.width, height: max(0, min(band.maxY, end) - band.minY))
        }
    }
}

extension GraphicsContext {
    /// Over as many whole lines as there is room for, or not at all. The margin on the left is
    /// always there, to line up with what is above. The others give way to the words. Cut off after
    /// less than four letters, it would say nothing.
    func write(_ title: String, _ size: CGFloat, in room: CGRect, margin: CGFloat = 0, _ ink: Color, isCrossedOut: Bool = false) {
        func text(_ words: String) -> ResolvedText { resolve(Text(words).font(DR.small(size)).kerning(-0.1).strikethrough(isCrossedOut).foregroundStyle(ink)) }
        func measure(_ words: String) -> CGSize { text(words).measure(in: CGSize(width: 10_000, height: 10_000)) }
        let line = measure("x").height, width = room.width - margin - min(margin, 1.5)
        // The letters themselves are lower than their line.
        guard line > 0, line * 0.8 <= room.height - 1 else { return }
        let lines = title.lines(max(1, Int((room.height - 1 + line * 0.15) / line)), width: width) { measure($0).width }
        guard lines.isLegible(width: width, measure: { measure($0).width }) else { return }
        let top = room.minY + min(margin, (room.height - CGFloat(lines.count) * line) / 2)
        for (index, words) in lines.enumerated() {
            draw(text(words), in: CGRect(x: room.minX + margin, y: top + CGFloat(index) * line, width: width, height: line + 0.5))
        }
    }
}

extension [String] {
    /// Whether these lines are whole, or show four letters at least before they are cut off.
    func isLegible(width: CGFloat, measure: (String) -> CGFloat) -> Bool {
        guard contains(where: { measure($0) > width }) else { return true }
        let seen = map { line in
            measure(line) <= width ? line : String(line.prefix((0..<line.count).last { measure(line.prefix($0) + "…") <= width } ?? 0))
        }
        return seen.joined().count { $0.isLetter || $0.isNumber } >= 4
    }
}

extension String {
    /// Broken between words, or in one that is too long where it may be. What is left over is all
    /// on the last line, to be cut off there.
    func lines(_ most: Int, width: CGFloat, measure: (String) -> CGFloat) -> [String] {
        var lines: [String] = [], rest = split(whereSeparator: \.isWhitespace).map(String.init)
        while !rest.isEmpty {
            if lines.count == most - 1 { return lines + [rest.joined(separator: " ")] }
            var line = rest.removeFirst()
            if measure(line) > width {
                let parts = line.hyphenated.components(separatedBy: "\u{AD}")
                if let count = (1..<max(1, parts.count)).last(where: { measure(parts[..<$0].joined() + "-") <= width }) {
                    rest.insert(parts[count...].joined(), at: 0)
                    line = parts[..<count].joined() + "-"
                }
            } else {
                while let next = rest.first, measure(line + " " + next) <= width { line += " " + rest.removeFirst() }
            }
            lines.append(line)
        }
        return lines
    }

    /// A word with hidden hyphens where it may be divided.
    var hyphenated: String {
        let result = NSMutableString(string: self), all = self as CFString
        var end = result.length
        while end > 0 {
            // From the end, so that the places before stay the same.
            end = CFStringGetHyphenationLocationBeforeIndex(all, end, CFRange(location: 0, length: CFStringGetLength(all)), 0, Locale.current as CFLocale, nil)
            if end > 0 { result.insert("\u{AD}", at: end) }
        }
        return result as String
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
