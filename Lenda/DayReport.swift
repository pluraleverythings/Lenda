import Foundation

/// What is left of today, in words for the ear. Written by fixed rules, so that it is never wrong
/// about a time and never makes anyone wait.
struct DayReport {
    let today: DayBucket
    let tomorrow: DayBucket?
    let now: Date
    let knowledge: Knowledge
    var clock = Date.FormatStyle.dateTime.hour().minute()

    /// No one keeps more than this in mind.
    private static let most = 6

    var text: String {
        let left = today.timed.filter { max($0.end, $0.start + 1) > now }
        let current = left.filter { $0.start <= now }, coming = left.filter { $0.start > now }
        var says: [String] = []

        // Something with hours can run right through the day too, and then none of it is free.
        let knowsFree = knowledge == .all && !today.busy.contains(where: \.coversDay)

        if let names = wholeDay(today) { says.append(String(localized: "All day: \(names).")) }
        let toDo = today.events.filter { $0.reminder != nil && $0.start <= now }
        if let names = names(toDo) { says.append(String(localized: "To do: \(names).")) }
        for event in current { says.append(String(localized: "Now: \(event.title), \(until(event)).")) }
        if let next = coming.first {
            let wait = Duration.seconds((next.start.timeIntervalSince(now) / 60).rounded(.up) * 60)
                .formatted(.units(allowed: [.hours, .minutes], width: .wide))
            says.append(String(localized: "Next is \(next.title), in \(wait), at \(time(next.start))\(place(next))\(clash(next, with: current))."))
            var busy = (current.map(\.end) + [next.end]).max() ?? next.end
            for event in coming.dropFirst().prefix(Self.most - 1) {
                if event.start < busy {
                    says.append(String(localized: "Overlapping, at \(time(event.start)), \(event.title)."))
                } else if event.start == busy {
                    says.append(String(localized: "Straight after, at \(time(event.start)), \(event.title)."))
                } else if knowsFree, event.start.timeIntervalSince(busy) >= 3600 {
                    says.append(String(localized: "Free from \(time(busy)) until \(time(event.start)), then \(event.title)."))
                } else {
                    says.append(String(localized: "At \(time(event.start)), \(event.title)."))
                }
                busy = max(busy, event.end)
            }
            let more = coming.dropFirst(Self.most)
            if let last = more.last {
                says.append(more.count == 1 ? String(localized: "And one more, \(last.title), at \(time(last.start)).")
                    : String(localized: "And \(more.count) more, the last at \(time(last.start))."))
            }
        } else if !current.isEmpty {
            says.append(String(localized: "Nothing after that today."))
        } else if !today.timed.isEmpty {
            says.append(String(localized: "Nothing more today."))
        } else {
            says.append(today.wholeDay.isEmpty ? String(localized: "Nothing on today.") : String(localized: "Nothing at a set time today."))
        }

        if let first = tomorrow?.timed.first(where: { !$0.startsEarlier }) {
            says.append(String(localized: "First tomorrow is \(first.title), at \(time(first.start))."))
        }
        if let names = tomorrow.flatMap(wholeDay) { says.append(String(localized: "All day tomorrow: \(names).")) }
        if knowledge == .some { says.append(String(localized: "Hidden calendars are left out.")) }
        return says.joined(separator: " ")
    }

    private func time(_ date: Date) -> String { date.formatted(clock) }

    private func until(_ event: DayEvent) -> String {
        event.end > today.interval.end ? String(localized: "until after midnight") : String(localized: "until \(time(event.end))")
    }

    /// The first few. Birthdays and holidays can add up.
    private func wholeDay(_ day: DayBucket) -> String? { names(day.wholeDay.filter { $0.reminder == nil }) }

    private func names(_ events: [DayEvent]) -> String? {
        let titles = events.map(\.title), more = titles.count - 3
        guard !titles.isEmpty else { return nil }
        return (titles.prefix(3) + (more > 0 ? [String(localized: "\(more) more")] : [])).formatted(.list(type: .and).locale(clock.locale))
    }

    private func clash(_ event: DayEvent, with current: [DayEvent]) -> String {
        current.last { $0.end > event.start }.map { String(localized: ", before \($0.title) ends") } ?? ""
    }

    /// Without the rest of an address. The site of a video call says nothing.
    private func place(_ event: DayEvent) -> String {
        guard let place = event.location?.split(whereSeparator: { $0 == "," || $0.isNewline }).first,
              event.link.flatMap(DayEvent.site).map({ !place.contains($0) }) ?? true else { return "" }
        return ", \(place.trimmingCharacters(in: .whitespaces))"
    }
}

/// Without what was declined, which is only there to be seen.
private extension DayBucket {
    var timed: [DayEvent] { timedEvents.filter { !$0.isDeclined } }
    var wholeDay: [DayEvent] { allDayEvents.filter { !$0.isDeclined } }
}
