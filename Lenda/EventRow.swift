import Foundation

/// An event in a day's written list, with what its badge needs to show how it relates to
/// the events around it: back to back ones join, overlapping ones stack.
struct EventRow: Identifiable, Equatable {
    /// An earlier event whose badge passes behind this row's.
    struct Underlying: Identifiable, Equatable {
        let event: DayEvent
        let level: Int
        /// Carries on behind the next row too.
        var continues: Bool
        var id: String { event.id }
    }

    let event: DayEvent
    /// How far this badge steps to the right: 0 unless it starts on top of another.
    let level: Int
    var underlying: [Underlying]
    /// The event this one runs straight on from.
    var joined: DayEvent?
    /// Reaches the next row, by running into a later event or by still going on.
    var continues: Bool

    var id: String { event.id }

    /// In words, what joining and stacking show.
    var relationText: String? {
        if !underlying.isEmpty {
            let titles = underlying.map(\.event).filter { $0.end > event.start }.map(\.title)
            if !titles.isEmpty { return String(localized: "overlaps \(titles.formatted())") }
        }
        return joined.map { String(localized: "straight after \($0.title)") }
    }

    /// - Parameter events: timed events in start order.
    static func rows(for events: [DayEvent]) -> [EventRow] {
        let successors = successors(in: events)
        var running: [(index: Int, level: Int)] = []
        return events.indices.map { i in
            func reachesNext(_ index: Int) -> Bool {
                i + 1 < events.count
                    && (events[index].end > events[i + 1].start || (successors[index] ?? 0) > i)
            }

            let joined = running.first { successors[$0.index] == i }
            running.removeAll {
                events[$0.index].end <= events[i].start && (successors[$0.index] ?? 0) <= i
            }
            // Take the lowest free step, or stay in line with the event this runs on from.
            let taken = Set(running.map(\.level))
            let level = joined?.level ?? (0...events.count).first { !taken.contains($0) } ?? 0

            let row = EventRow(
                event: events[i],
                level: level,
                underlying: running.map {
                    Underlying(event: events[$0.index], level: $0.level, continues: reachesNext($0.index))
                },
                joined: joined.map { events[$0.index] },
                continues: reachesNext(i)
            )
            running.append((i, level))
            return row
        }
    }

    /// Rows cut out of a longer list, without the ends that led to rows elsewhere.
    static func column(_ rows: ArraySlice<EventRow>) -> [EventRow] {
        var rows = Array(rows)
        guard let last = rows.indices.last else { return rows }
        rows[0].joined = nil
        rows[last].continues = false
        for i in rows[last].underlying.indices { rows[last].underlying[i].continues = false }
        return rows
    }

    /// Which event each one runs into, at most one to one. Prefers an event with some
    /// length, so a reminder at the same minute doesn't come between two meetings.
    private static func successors(in events: [DayEvent]) -> [Int: Int] {
        var result: [Int: Int] = [:]
        var taken = Set<Int>()
        for i in events.indices {
            let next = events.indices.filter { $0 > i && !taken.contains($0) && events[i].leads(into: events[$0]) }
            guard let match = next.first(where: { events[$0].end > events[$0].start }) ?? next.first else { continue }
            result[i] = match
            taken.insert(match)
        }
        return result
    }
}
