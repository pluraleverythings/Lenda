import SwiftUI

/// One day of the week page. Today is written out in full; the others are one line per
/// event, and a day with nothing on is a single thin line.
struct DaySection: View {
    let day: DayBucket
    let density: Density
    let today: Date
    let clock: () -> Date
    let calendar: Calendar

    @State private var showingSummary = false
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .title3) private var labelWidth: CGFloat = 32

    private var isToday: Bool { day.date == today }
    private var isPast: Bool { day.date < today }

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            dayLabel.dynamicTypeSize(...DR.largestLabel)
            Group {
                if isToday {
                    TodayDetail(day: day, density: density, clock: clock, calendar: calendar)
                } else {
                    lines
                }
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .padding(.vertical, density.rowPadding)
        .padding(.horizontal, DR.horizontalPadding)
        .fixedSize(horizontal: false, vertical: true)
        .sheet(isPresented: $showingSummary) { DaySummarySheet(day: day) }
    }

    private var dayLabel: some View {
        let weekday = Text(day.date.formatted(.dateTime.weekday(.abbreviated)).lowercased())
            .font(DR.type(.caption2, .medium))
            .foregroundStyle(isToday ? DR.accentInk : DR.inkSecondary)
        let number = Text(day.date.formatted(.dateTime.day()))
            .foregroundStyle(isPast ? DR.inkSecondary : DR.ink)
        return Button { showingSummary = true } label: {
            Group {
                if day.events.isEmpty && !isToday {
                    // In line with the text of the days above and below.
                    HStack(alignment: .firstTextBaseline, spacing: 16) {
                        weekday.frame(width: labelWidth, alignment: .leading)
                        number.font(DR.type(.footnote))
                    }
                } else {
                    VStack(alignment: .leading, spacing: 0) {
                        weekday
                        if isToday { todayKey } else { number.font(DR.type(.title3)) }
                    }
                    .frame(width: labelWidth, alignment: .leading)
                }
            }
            .fixedSize()
            // Reaches into the margin and the gap beside it.
            .contentShape(Rectangle().inset(by: -8))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(.isHeader)
        .accessibilityLabel(day.date.formatted(date: .complete, time: .omitted))
        .accessibilityValue([isToday ? "Today" : nil, day.events.isEmpty ? "No events" : nil]
            .compactMap { $0 }.joined(separator: ", "))
        .accessibilityHint("Opens the day summary")
    }

    /// Today's date on a round orange key, like the one that matters on a calculator.
    private var todayKey: some View {
        Text(day.date.formatted(.dateTime.day()))
            .font(DR.type(.body, .medium))
            .foregroundStyle(DR.onAccentKey)
            .frame(width: labelWidth - 2, height: labelWidth - 2)
            .background {
                Circle().fill(DR.accentKey).shadow(color: .black.opacity(0.3), radius: 0.5, y: 0.75)
            }
            .padding(.top, 2)
    }

    @ViewBuilder
    private var lines: some View {
        let rows = EventRow.rows(for: day.timedEvents)
        VStack(alignment: .leading, spacing: density.lineSpacing) {
            ForEach(day.allDayEvents) { WholeDayLine(event: $0, density: density, isPast: isPast) }
            if density == .columns && rows.count > 3 && !typeSize.isAccessibilitySize {
                // Read down, then across, like a newspaper.
                let half = (rows.count + 1) / 2
                HStack(alignment: .top, spacing: 8) {
                    column(rows.prefix(half))
                    column(rows.dropFirst(half))
                }
            } else {
                column(rows[...])
            }
        }
    }

    private func column(_ rows: ArraySlice<EventRow>) -> some View {
        VStack(alignment: .leading, spacing: density.lineSpacing) {
            ForEach(EventRow.column(rows)) { EventLine(row: $0, density: density, isPast: isPast) }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }
}

// MARK: - Today

/// Today to scale at the top, then every event with its length, and where we are now.
private struct TodayDetail: View {
    let day: DayBucket
    let density: Density
    let clock: () -> Date
    let calendar: Calendar

    var body: some View {
        TimelineView(.everyMinute) { _ in
            let now = clock()
            VStack(alignment: .leading, spacing: density.lineSpacing) {
                DayStripView(day: day, strip: DayStrip(day: day, calendar: calendar), now: now)
                    .padding(.bottom, 2)
                ForEach(day.allDayEvents) { WholeDayLine(event: $0, density: density) }
                // One loop, so an event keeps its open popover when the marker passes it.
                let next = day.timedEvents.first { $0.start > now }?.id
                ForEach(EventRow.rows(for: day.timedEvents)) { row in
                    if row.id == next { nowMarker(now, above: row) }
                    EventLine(row: row, density: density, detailed: true, isPast: row.event.end <= now, now: now)
                }
                if next == nil { nowMarker(now) }
                if day.events.isEmpty {
                    Text("Nothing on today").font(density.font).foregroundStyle(DR.inkSecondary)
                }
            }
        }
    }

    /// Sits between two rows; the colours of events that carry on past it run through.
    private func nowMarker(_ now: Date, above row: EventRow? = nil) -> some View {
        var lines = row?.underlying.map { (color: $0.event.color, level: $0.level) } ?? []
        if let row, let joined = row.joined { lines.append((joined.color, row.level)) }
        return HStack(spacing: 6) {
            ClockText(time: ClockTime(now), density: .compact)
                .foregroundStyle(DR.accentInk)
                .padding(.leading, 8 + BadgeShape.step(lines.map(\.level).max() ?? 0))
            Rectangle().frame(height: 1)
        }
        .foregroundStyle(DR.accent)
        .background(alignment: .leading) {
            ForEach(lines, id: \.level) { line in
                line.color.frame(width: 3)
                    .padding(.bottom, -density.lineSpacing)
                    .offset(x: BadgeShape.step(line.level))
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Now, \(now.formatted(.clockTime))")
    }
}

/// Today to scale, drawn like a radio dial: a fine scale, what is on as bands below it,
/// and the needle at now.
private struct DayStripView: View {
    let day: DayBucket
    let strip: DayStrip
    let now: Date

    private let inset: CGFloat = 10

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width - inset * 2
            ZStack(alignment: .topLeading) {
                ForEach(strip.ticks, id: \.self) { tick in
                    Text(tick.formatted(.dateTime.hour()))
                        .font(.custom("Helvetica Neue", fixedSize: 11))
                        .foregroundStyle(DR.inkSecondary)
                        .fixedSize()
                        .position(x: strip.fraction(tick) * width, y: 9)
                }
                Path { path in
                    for half in stride(from: strip.window.start, through: strip.window.end, by: 1800) {
                        let isHour = half.timeIntervalSince(strip.window.start)
                            .truncatingRemainder(dividingBy: 3600) == 0
                        let x = strip.fraction(half) * width
                        path.move(to: CGPoint(x: x, y: 23))
                        path.addLine(to: CGPoint(x: x, y: strip.ticks.contains(half) ? 16 : isHour ? 18 : 20.5))
                    }
                }
                .stroke(DR.inkSecondary, lineWidth: 0.75)
                ForEach(day.timedEvents) { event in
                    let x = strip.fraction(event.start) * width
                    event.color.opacity(event.end <= now ? 0.45 : 0.9)
                        .frame(width: max(2, strip.fraction(event.end) * width - x), height: 5)
                        .offset(x: x, y: 25)
                }
                if strip.window.contains(now) {
                    Needle().fill(DR.accent).frame(width: 9)
                        .offset(x: strip.fraction(now) * width - 4.5)
                }
            }
            .padding(.horizontal, inset)
        }
        .frame(height: 34)
        .background(DR.window)
        .clipShape(RoundedRectangle(cornerRadius: 4))
        .accessibilityHidden(true)
    }
}

// MARK: - One event

/// A whole-day event: colour and title.
private struct WholeDayLine: View {
    let event: DayEvent
    let density: Density
    var isPast = false

    var body: some View {
        EventButton(event: event, gap: density.lineSpacing) {
            Text(event.title)
                .font(density.font)
                .foregroundStyle(isPast ? DR.inkSecondary : DR.ink)
                .lineLimit(density.titleLines)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, 8)
                .overlay(alignment: .leading) {
                    event.color.opacity(isPast ? 0.5 : 1).frame(width: 3)
                }
        }
    }
}

/// A timed event: badge and title. `detailed` adds the end time, length and place.
private struct EventLine: View {
    let row: EventRow
    let density: Density
    var detailed = false
    var isPast = false
    /// Set on today, where an event underneath may be over while this one isn't.
    var now: Date?

    @Environment(\.dynamicTypeSize) private var typeSize

    private var event: DayEvent { row.event }
    private var stacked: Bool { typeSize.isAccessibilitySize }

    var body: some View {
        EventButton(event: event, relation: row.relationText, gap: density.lineSpacing) {
            // At accessibility sizes the times alone fill a line, so the title goes below.
            let layout = stacked
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
                : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 8))
            // Keeps text below the badge clear of its coloured edge.
            let indent: CGFloat = stacked ? BadgeShape.step(row.level) + 8 : 0
            layout {
                // The badges behind count towards the width, so a title clears all of them.
                ZStack(alignment: Alignment(horizontal: .leading, vertical: .firstTextBaseline)) {
                    ForEach(row.underlying) { under in
                        badge(under.event).hidden().padding(.leading, BadgeShape.step(under.level))
                    }
                    badge(event)
                        .foregroundStyle(isPast ? DR.inkSecondary : DR.ink)
                        .padding(.leading, BadgeShape.step(row.level))
                }
                title.lineLimit(stacked ? nil : density.titleLines).padding(.leading, indent)
                if !stacked { Spacer(minLength: 0) }
                if detailed, let duration = event.durationText {
                    Text(duration).font(DR.type(.caption)).foregroundStyle(DR.inkSecondary).fixedSize()
                        .padding(.leading, indent)
                }
            }
            .font(density.font)
            .multilineTextAlignment(.leading)
            .background(alignment: .topLeading) { shapes }
        }
    }

    private func badge(_ event: DayEvent) -> some View {
        TimeBadge(event: event, density: density, showsEnd: detailed)
    }

    /// Drawn behind the whole line rather than behind the badge, so that shapes reaching
    /// the next line still do when a title wraps.
    private var shapes: some View {
        ZStack(alignment: .topLeading) {
            ForEach(row.underlying) { under in
                shape(under.event, level: under.level, joinsAbove: true, continues: under.continues,
                      isPast: now.map { under.event.end <= $0 } ?? isPast,
                      // Stops short when it ends first, so the badge on top hangs over it.
                      height: under.event.end < event.end ? 0.6 : 1)
            }
            shape(event, level: row.level, joinsAbove: row.joined != nil, continues: row.continues,
                  isPast: isPast, isOnTop: !row.underlying.isEmpty, showsDot: row.joined != nil)
        }
    }

    private func shape(_ event: DayEvent, level: Int, joinsAbove: Bool, continues: Bool, isPast: Bool,
                       height: CGFloat = 1, isOnTop: Bool = false, showsDot: Bool = false) -> some View {
        badge(event).hidden()
            .frame(maxHeight: continues ? .infinity : nil)
            .background {
                GeometryReader { proxy in
                    BadgeShape(color: event.color, isPast: isPast, joinsAbove: joinsAbove,
                               joinsBelow: continues, isOnTop: isOnTop, showsDot: showsDot,
                               gap: density.lineSpacing)
                        .frame(height: proxy.size.height * (continues ? 1 : height))
                }
            }
            .padding(.leading, BadgeShape.step(level))
    }

    private var title: Text {
        let name = Text(event.title).foregroundStyle(isPast ? DR.inkSecondary : DR.ink)
        guard detailed, let location = event.location else { return name }
        return name + Text("  \(location)").foregroundStyle(DR.inkSecondary)
    }
}

/// Makes a line tappable for its event's details, and reads it out as one element.
private struct EventButton<Label: View>: View {
    let event: DayEvent
    var relation: String?
    /// Space between lines, shared out so there are no dead strips between targets.
    let gap: CGFloat
    @ViewBuilder let label: Label

    @State private var showingDetail = false

    var body: some View {
        Button { showingDetail = true } label: {
            label.contentShape(Rectangle().inset(by: -gap / 2))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([event.title, event.timeText(), relation, event.location, event.calendarName]
            .compactMap { $0 }.joined(separator: ", "))
        .accessibilityAddTraits(.isButton)
        .popover(isPresented: $showingDetail) { detail }
    }

    private var detail: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Circle().fill(event.color).frame(width: 8, height: 8)
                Text(event.title).font(DR.type(.subheadline, .semibold)).foregroundStyle(DR.ink)
            }
            Text(event.spanText).font(DR.type(.footnote)).foregroundStyle(DR.inkSecondary)
            Text([event.location, event.calendarName].compactMap { $0 }.joined(separator: "\n"))
                .font(DR.type(.footnote)).foregroundStyle(DR.inkSecondary)
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: 300, alignment: .leading)
        .padding(12)
        .presentationCompactAdaptation(.popover)
        .presentationBackground(DR.key)
    }
}
