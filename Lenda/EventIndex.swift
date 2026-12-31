import Foundation

/// What search looks through: events read once, in a form that takes no time to go over.
struct EventIndex: Sendable {
    struct Hit: Identifiable, Equatable, Sendable {
        /// Its series, kept because working it out takes time and lists compare it a lot.
        let id: String
        let event: SourceEvent
        /// One of several, of which only this one is listed.
        let repeats: Bool

        /// The day to open: today when it is on now, however long ago it began.
        func date(at now: Date) -> Date { event.start <= now && event.end > now ? now : event.start }
    }

    struct Hits: Equatable, Sendable {
        /// On now or still to come, nearest first.
        var coming: [Hit] = []
        /// Most recent first.
        var past: [Hit] = []
        var count: Int { coming.count + past.count }
    }

    /// The times of a repeating event that read the same, or a single event.
    private struct Entry {
        let series, text: String
        let times: [SourceEvent]
    }

    private struct Reading: Hashable {
        let series, title: String
        let location: String?
    }

    private let entries: [Entry]

    init(_ events: [SourceEvent]) {
        entries = Dictionary(grouping: events) {
            Reading(series: $0.series, title: $0.title, location: $0.location)
        }.map { reading, times in
            let text = [reading.title, DayEvent.shortened(reading.location)].compactMap { $0 }.joined(separator: "\n")
            return Entry(series: reading.series, text: Self.plain(text), times: times.sorted { $0.start < $1.start })
        }
    }

    /// Every word has to be somewhere in the title or the place. Called off, it finds nothing.
    func hits(for query: String, at now: Date) -> Hits {
        let words = Self.words(query)
        guard !words.isEmpty else { return Hits() }
        var found: [String: Hit] = [:]
        for entry in entries {
            if Task.isCancelled { return Hits() }
            guard words.allSatisfy({ entry.text.contains($0) }) else { continue }
            guard let first = entry.times.first, let last = entry.times.last else { continue }
            let coming = entry.times.filter { $0.end > now }
            // One of a series that was declined says nothing of the others.
            let event = coming.first { $0.answer != .declined } ?? coming.first ?? last
            // A time that was changed reads differently, but is still one of the series.
            if let other = found[entry.series] {
                found[entry.series] = Hit(id: entry.series, event: Self.nearer(event, other.event, to: now), repeats: true)
            } else {
                found[entry.series] = Hit(id: entry.series, event: event, repeats: first.start < last.start)
            }
        }
        let sorted = found.values.sorted { a, b in
            a.event.start == b.event.start ? (a.event.title, a.id) < (b.event.title, b.id) : a.event.start < b.event.start
        }
        return Hits(coming: sorted.filter { $0.event.end > now }, past: sorted.filter { $0.event.end <= now }.reversed())
    }

    private static func nearer(_ a: SourceEvent, _ b: SourceEvent, to now: Date) -> SourceEvent {
        switch (a.end > now, b.end > now) {
        case (true, true): a.start < b.start ? a : b
        case (false, false): a.start > b.start ? a : b
        case (let aIsComing, _): aIsComing ? a : b
        }
    }

    // MARK: - Text

    static func words(_ query: String) -> [String] { plain(query).split(whereSeparator: \.isWhitespace).map(String.init) }

    /// Without case and accents, and with the apostrophe that the keyboard curls straight.
    private static func plain(_ text: String) -> String {
        text.replacing("’", with: "'").folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
    }
}
