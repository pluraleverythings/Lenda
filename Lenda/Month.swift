import SwiftUI

/// A month as one page of whole weeks, which takes in a few days of the months beside it.
struct Month {
    /// What runs over days, across the part of them that lies in one week.
    struct Band {
        let event: DayEvent
        let row: Int
        /// From 0 at the start of the week to 7 at its end, so that one setting out on Friday evening does so late on Friday.
        let span: ClosedRange<Double>
        /// It goes on in the week before or after.
        let isCutBefore, isCutAfter: Bool
        var line = 0
    }

    let interval: DateInterval
    let weeks: [[DayBucket]]
    let bands: [Band]
    let calendar: Calendar
    /// Of every day alike, so that what is at the same height is at the same time.
    let hours: ClosedRange<Int>

    init(interval: DateInterval, weeks: [[DayBucket]], calendar: Calendar) {
        self.interval = interval
        self.weeks = weeks
        self.calendar = calendar
        let hours = weeks.joined().filter { interval.start <= $0.date && $0.date < interval.end }
            .map { DayStrip.hours(of: $0.withoutTravels, calendar: calendar, now: nil, outline: nil, ignoresNightBefore: true) }
        self.hours = (hours.map(\.lowerBound).min() ?? 8)...(hours.map(\.upperBound).max() ?? 20)
        bands = weeks.enumerated().flatMap { Self.bands(in: $1, row: $0) }
    }

    /// Travels and days off, but also a birthday or something to do that day. A party that goes on past midnight is not one.
    static func isBand(_ event: DayEvent) -> Bool { event.ink == nil && (event.coversDay || event.end.timeIntervalSince(event.start) >= 86_400) }

    /// More than a day, also on the longest one there is.
    static func isLong(_ event: DayEvent) -> Bool { isBand(event) && event.end.timeIntervalSince(event.start) > (event.isAllDay ? 90_000 : 0) }

    func strip(for day: DayBucket) -> DayStrip { DayStrip(day: day, hours: hours, calendar: calendar) }

    private static func bands(in week: [DayBucket], row: Int) -> [Band] {
        guard let first = week.first, let last = week.last else { return [] }
        /// Counted by the day, because one can be an hour longer than another.
        func place(_ date: Date) -> Double {
            guard let column = week.firstIndex(where: { date < $0.interval.end }) else { return 7 }
            return Double(column) + max(0, date.timeIntervalSince(week[column].date) / week[column].interval.duration)
        }
        var seen = Set<String>()
        var bands = week.flatMap(\.events).filter { isBand($0) && seen.insert($0.occurrence).inserted }.map { event in
            Band(event: event, row: row, span: place(event.start)...max(place(event.start), place(event.end)),
                 isCutBefore: event.start < first.date, isCutAfter: event.end > last.interval.end)
        }
        // The long ones first, so that it is never a birthday that takes a travel's place.
        .sorted { a, b in
            func rank(_ band: Band) -> (Int, Int, Double, Double, String) {
                (band.event.isDeclined ? 1 : 0, isLong(band.event) ? 0 : 1, band.span.lowerBound, band.span.lowerBound - band.span.upperBound, band.event.title)
            }
            return rank(a) < rank(b)
        }
        for index in bands.indices {
            let taken = Set(bands[..<index].filter { $0.span.lowerBound < bands[index].span.upperBound && $0.span.upperBound > bands[index].span.lowerBound }.map(\.line))
            bands[index].line = (0...index).first { !taken.contains($0) } ?? index
        }
        return bands
    }
}

/// Where everything is on a month's page, for drawing it and for finding it under a finger.
struct MonthShape {
    let month: Month
    /// All the days.
    let frame: CGRect

    static let gap: CGFloat = 3, rowGap: CGFloat = 5
    /// For the date on a day, above what is on it.
    static let head: CGFloat = 20
    private static let thin: CGFloat = 3.5
    /// Of a written band: higher in larger type, which the page follows up to one step.
    private static var line: CGFloat { min(18, 6 + UIFontMetrics(forTextStyle: .caption2).scaledValue(for: 10)) }

    private var width: CGFloat { (frame.width - 6 * Self.gap) / 7 }
    private var height: CGFloat { (frame.height - Self.rowGap * CGFloat(month.weeks.count - 1)) / CGFloat(max(1, month.weeks.count)) }

    /// How many lines are written. More than that are only lines, which are all still there.
    private var written: Int { min(3, Int((height - Self.head) * 0.52 / Self.line)) }
    private func top(ofLine line: Int) -> CGFloat { CGFloat(min(line, written)) * Self.line + CGFloat(max(0, line - written)) * Self.thin }
    /// For the whole of a week, so that its days have their hours at the same height. Never more than leaves those half.
    private func bandsHeight(row: Int) -> CGFloat {
        min(top(ofLine: (month.bands.lazy.filter { $0.row == row }.map(\.line).max() ?? -1) + 1), (height - Self.head) * 0.6)
    }

    func cell(row: Int, column: Int) -> CGRect {
        CGRect(x: frame.minX + CGFloat(column) * (width + Self.gap), y: frame.minY + CGFloat(row) * (height + Self.rowGap), width: width, height: height)
    }

    func cell(of date: Date) -> CGRect? {
        for (row, week) in month.weeks.enumerated() {
            if let column = week.firstIndex(where: { $0.interval.start <= date && date < $0.interval.end }) { return cell(row: row, column: column) }
        }
        return nil
    }
    private func day(of date: Date) -> DayBucket? { month.weeks.joined().first { $0.interval.start <= date && date < $0.interval.end } }

    /// The day at or nearest to a point.
    func day(at point: CGPoint) -> DayBucket? {
        guard !month.weeks.isEmpty else { return nil }
        let week = month.weeks[min(max(0, Int((point.y - frame.minY) / (height + Self.rowGap))), month.weeks.count - 1)]
        return week.isEmpty ? nil : week[min(max(0, Int((point.x - frame.minX) / (width + Self.gap))), week.count - 1)]
    }

    /// Those there is no room for are left out.
    var bands: [(band: Month.Band, frame: CGRect, isWritten: Bool)] {
        month.bands.compactMap { band in
            let isWritten = band.line < written, y = top(ofLine: band.line), tall = isWritten ? Self.line - 2 : Self.thin - 1.5
            guard y + tall <= bandsHeight(row: band.row) + 0.5 else { return nil }
            /// The gap after a day belongs to neither.
            func x(_ place: Double) -> CGFloat {
                let column = min(6, Int(place))
                return CGFloat(column) * (width + Self.gap) + CGFloat(place - Double(column)) * width
            }
            // Its last day is the one before, when it ends at midnight.
            let end = band.span.upperBound == band.span.upperBound.rounded() && band.span.upperBound > band.span.lowerBound
                ? x(band.span.upperBound - 1) + width : x(band.span.upperBound)
            let start = min(x(band.span.lowerBound), 7 * width + 6 * Self.gap - 6)
            let row = cell(row: band.row, column: 0)
            return (band, CGRect(x: frame.minX + start, y: row.minY + Self.head + y, width: max(6, end - start), height: tall), isWritten)
        }
    }

    /// The part of a day that is its dial.
    func track(in cell: CGRect) -> CGRect {
        let top = Self.head + bandsHeight(row: Int(((cell.minY - frame.minY) / (height + Self.rowGap)).rounded())) + 2
        return CGRect(x: cell.minX, y: cell.minY + top, width: cell.width, height: cell.height - top)
    }

    func marks(of day: DayBucket, in cell: CGRect) -> [(event: DayEvent, band: CGRect)] {
        DayDial.bands(of: day.withoutTravels, on: month.strip(for: day), in: track(in: cell))
    }

    /// Where something goes that isn't there yet.
    func place(of slot: Slot) -> CGRect? {
        guard let day = day(of: slot.start), let cell = cell(of: slot.start) else { return nil }
        let strip = month.strip(for: day), track = track(in: cell), tall = max(6, CGFloat(strip.fraction(slot.end) - strip.fraction(slot.start)) * track.height)
        return CGRect(x: cell.minX, y: min(track.minY + CGFloat(strip.fraction(slot.start)) * track.height, cell.maxY - tall), width: cell.width, height: tall)
    }

    /// What is under a finger that rests.
    func find(_ point: CGPoint) -> Found? {
        var marks = bands.map { Found.event($0.band.event, $0.frame) }
        if let day = day(at: point), let cell = cell(of: day.date) { marks += self.marks(of: day, in: cell).map { .event($0.event, $0.band) } }
        return Found.nearest(to: point, in: marks)
    }

    /// An event under a finger, at the same hour on the day there.
    func move(_ event: DayEvent, to finger: CGPoint) -> Found? {
        guard !Month.isBand(event), frame.insetBy(dx: -24, dy: -24).contains(finger), let day = day(at: finger),
              let days = month.calendar.dateComponents([.day], from: month.calendar.startOfDay(for: event.start), to: day.date).day,
              let start = month.calendar.date(byAdding: .day, value: days, to: event.start) else { return nil }
        let slot = Slot(start: start, end: start + event.end.timeIntervalSince(event.start))
        return place(of: slot).map { .moved(event, slot, $0) }
    }
}

extension GraphicsContext {
    /// A month's page, all but what changes by itself.
    func draw(_ shape: MonthShape, today: Date, now: Date, titleSize: CGFloat) {
        let key = DR.key.resolve(in: environment)
        for (row, week) in shape.month.weeks.enumerated() {
            for (column, day) in week.enumerated() {
                let cell = shape.cell(row: row, column: column), isToday = day.date == today
                // Of another month, a day has no ground of its own.
                let isOwn = shape.month.interval.contains(day.date) && day.date < shape.month.interval.end
                let isWeekend = shape.month.calendar.isDateInWeekend(day.date)
                var context = self
                context.clip(to: Path(roundedRect: cell, cornerRadius: 5))
                if isOwn { context.fill(Path(cell), with: isToday ? .color(DR.today) : .color(DR.rule.opacity(isWeekend ? 0.55 : 0.3))) }
                context.opacity = isOwn ? 1 : 0.4
                let track = shape.track(in: cell), strip = shape.month.strip(for: day)
                // Noon, to tell the morning from the afternoon by.
                if let noon = strip.ticks.first(where: { shape.month.calendar.component(.hour, from: $0) == 12 }) {
                    context.fill(Path(CGRect(x: cell.minX, y: track.minY + CGFloat(strip.fraction(noon)) * track.height - 0.5, width: cell.width, height: 1)), with: .color(DR.inkSecondary.opacity(0.3)))
                }
                for (event, band) in shape.marks(of: day, in: cell) { context.fill(band, as: event, isOver: event.isOver(at: now)) }
                if isToday {
                    context.fill(Path(CGRect(x: cell.minX, y: track.minY + CGFloat(strip.fraction(now)) * track.height - 0.75, width: cell.width, height: 1.5)), with: .color(DR.accent))
                }
                context.opacity = 1
                let ink = isToday ? DR.accentInk : !isOwn || day.date < today ? DR.inkSecondary : DR.ink
                context.draw(DR.numeral(day.date, MonthShape.numeral).foregroundStyle(ink), at: CGPoint(x: cell.minX + 5, y: cell.minY + 11), anchor: .leading)
                if let drop = day.allDayEvents.lazy.compactMap(\.ink).first {
                    InkDrop.draw(drop, in: CGRect(x: cell.maxX - 15, y: cell.minY + 4, width: 12, height: 13), context)
                }
            }
        }
        for (band, frame, isWritten) in shape.bands {
            let event = band.event, isOver = event.isOver(at: now), color = event.color.opacity(isOver ? 0.5 : 1)
            let solid = event.color.resolve(in: environment), isHollow = event.isUnsure || event.isDeclined
            guard isWritten else {
                fill(Path(frame), with: .color(color))
                continue
            }
            guard Month.isLong(event) else {
                // Only on for a day: in grey over a line, as in the week.
                let y = frame.maxY - 1
                stroke(Path { $0.addLines([CGPoint(x: frame.minX, y: y), CGPoint(x: frame.maxX, y: y)]) }, with: .color(color),
                       style: StrokeStyle(lineWidth: 2, dash: event.answer == .maybe ? [6, 3] : event.isUnsure ? [2, 3] : []))
                write(event.title, titleSize, in: CGRect(x: frame.minX + 1, y: frame.minY, width: frame.width - 1, height: frame.height - 1), DR.inkSecondary, isCrossedOut: event.isDeclined)
                continue
            }
            // Round where it begins and ends, and square where it goes on.
            let before: CGFloat = band.isCutBefore ? 0 : 4, after: CGFloat = band.isCutAfter ? 0 : 4
            func path(_ inset: CGFloat) -> Path {
                UnevenRoundedRectangle(topLeadingRadius: before, bottomLeadingRadius: before, bottomTrailingRadius: after, topTrailingRadius: after).path(in: frame.insetBy(dx: inset, dy: inset))
            }
            fill(path(0), with: .color(DR.key))
            if isHollow {
                stroke(path(0.75), with: .color(color), style: StrokeStyle(lineWidth: event.isDeclined ? 1 : 1.5, dash: event.answer == .maybe ? EventBar.dash : []))
            } else {
                fill(path(0), with: .color(color))
            }
            let ink = event.isDeclined || (isHollow && isOver) ? DR.inkSecondary : isHollow ? DR.ink : DR.lettering(on: isOver ? solid.halfway(to: key) : solid)
            write(event.title, titleSize, in: frame, margin: 4, ink, isCrossedOut: event.isDeclined)
        }
    }
}

extension MonthShape { static let numeral: CGFloat = 15 }
