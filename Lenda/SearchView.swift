import SwiftUI

/// What is typed and what it finds, for as long as search is open.
@MainActor @Observable
final class EventSearch {
    var query = ""
    private(set) var index: EventIndex?
    /// Tells one reading of the calendars from the next.
    private(set) var readings = 0
    /// With the words it is for, because more may have been typed since.
    private(set) var answer: (words: [String], hits: EventIndex.Hits)?

    /// The answer that was said last.
    @ObservationIgnored private var said: (words: [String], count: Int)?

    /// For as long as search is open. A change doesn't cut a reading short, or a sync would
    /// never let one finish: all there were since are read together after a pause.
    func read(_ store: CalendarStore, pause: Duration = .seconds(1)) async {
        var revision: Int?
        while !Task.isCancelled {
            if revision != store.revision {
                revision = store.revision
                guard let index = await store.readIndex(), !Task.isCancelled else { return }
                self.index = index
                readings += 1
            }
            try? await Task.sleep(for: pause)
        }
    }

    /// How much was found, unless that was said already.
    func news() -> String? {
        defer { said = answer.map { ($0.words, $0.hits.count) } }
        guard let (words, hits) = answer, said?.words != words || said?.count != hits.count else { return nil }
        return hits.count == 0 ? String(localized: "Nothing found") : String(localized: "\(hits.count) found")
    }

    func find(at now: Date) async {
        let words = EventIndex.words(query)
        guard let index, !words.isEmpty else { return answer = nil }
        let hits = await Self.hits(in: index, for: query, at: now)
        // A letter typed since has started a search of its own.
        if !Task.isCancelled { answer = (words, hits) }
    }

    /// Off the main thread.
    nonisolated private static func hits(in index: EventIndex, for query: String, at now: Date) async -> EventIndex.Hits {
        index.hits(for: query, at: now)
    }
}

/// The lens in the header and the line to write on that it grows into, in one shape.
struct SearchBox: View {
    let search: EventSearch?
    let open: () -> Void
    let close: () -> Void

    @FocusState private var isWriting: Bool

    var body: some View {
        HStack(spacing: 0) {
            Button(action: open) { icon("magnifyingglass") }
                .accessibilityLabel("Search")
                .allowsHitTesting(search == nil)
                .accessibilityHidden(search != nil)
            if let search {
                @Bindable var search = search
                TextField("Search", text: $search.query, prompt: Text("Search").foregroundStyle(DR.inkSecondary))
                    .font(DR.type(.body)).foregroundStyle(DR.ink)
                    .focused($isWriting)
                    .accessibilityLabel("Search")
                    .autocorrectionDisabled()    // names
                    .submitLabel(.search)
                Button(action: close) { icon("xmark") }.accessibilityLabel("Close search")
            }
        }
        .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
        .clipShape(Capsule())
        // Set into the casing, unlike a key.
        .background {
            Capsule().fill(DR.windowFill).padding(.vertical, 3)
                // Solid all the while it moves, over what it passes.
                .animation(search == nil ? .linear(duration: 0.1).delay(0.2) : .linear(duration: 0.05)) { $0.opacity(search == nil ? 0 : 1) }
        }
        // A moment later, or the page would be moved along with the keyboard.
        .task(id: search == nil) {
            if search != nil { isWriting = true } else {
                UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
            }
        }
    }

    private func icon(_ name: String) -> some View {
        Image(systemName: name).font(DR.type(.headline)).foregroundStyle(DR.inkSecondary)
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
    }
}

/// What was found, in the place of the days.
struct SearchResults: View {
    @ObservedObject var store: CalendarStore
    let search: EventSearch
    let pick: (Date) -> Void

    private static let batch = 200
    /// How many are listed so far. All at once, thousands would hold up the typing.
    @State private var limit = batch

    var body: some View {
        let now = store.now()
        ScrollViewReader { scroller in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    if EventIndex.words(search.query).isEmpty {
                        note("Titles and places, from a year ago to two years ahead.")
                    } else if search.index == nil {
                        note("Looking…")
                    } else if let (words, hits) = search.answer {
                        if hits.count == 0 {
                            note(store.knowledge == .some ? "Nothing found. Some calendars are hidden." : "Nothing found.")
                        }
                        section("Coming", hits.coming.prefix(limit), words: words, now: now)
                        section("Past", hits.past.prefix(max(0, limit - hits.coming.count)), words: words, now: now)
                        if hits.count > limit { Color.clear.frame(height: 1).id(limit).onAppear { limit += Self.batch } }    // more, once the end comes near
                    }
                }
                .padding(.horizontal, DR.horizontalPadding)
                .padding(.bottom, 16)
                .id(0)
            }
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: search.answer?.words) {
                limit = Self.batch
                scroller.scrollTo(0, anchor: .top)
            }
        }
        .task { await search.read(store) }
        .task(id: [search.query, "\(search.readings)"]) {
            await search.find(at: store.now())
            // Said once the typing pauses, or it would talk over the letters.
            try? await Task.sleep(for: .seconds(1))
            if !Task.isCancelled, let news = search.news() { AccessibilityNotification.Announcement(news).post() }
        }
    }

    private func note(_ text: LocalizedStringKey) -> some View {
        Text(text).font(DR.type(.subheadline)).foregroundStyle(DR.inkSecondary).padding(.top, 16)
    }

    @ViewBuilder
    private func section(_ title: LocalizedStringKey, _ hits: ArraySlice<EventIndex.Hit>, words: [String], now: Date) -> some View {
        if !hits.isEmpty {
            Text(title).font(DR.type(.footnote, .medium)).foregroundStyle(DR.inkSecondary)
                .accessibilityAddTraits(.isHeader)
                .padding(.top, 20).padding(.bottom, 6)
            ForEach(hits) { hit in
                HitLine(hit: hit, words: words, now: now, calendar: store.calendar) { pick(hit.date(at: store.now())) }
            }
        }
    }
}

/// One event: when, beside what and where.
private struct HitLine: View {
    let hit: EventIndex.Hit
    let words: [String]
    let now: Date
    let calendar: Calendar
    let pick: () -> Void

    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .footnote) private var dateWidth: CGFloat = 88

    var body: some View {
        // One view whatever is in it, so that the list knows its rows without building them.
        VStack(spacing: 0) {
            if let day = calendar.dateInterval(of: .day, for: hit.event.start), let event = DayEvent.project(hit.event, onto: day) { line(event) }
        }
    }

    private func line(_ event: DayEvent) -> some View {
        let isPast = event.isOver(at: now)
        // How long it goes on, when that is for days.
        let span = event.end.timeIntervalSince(event.start) > 86_400 && event.spanText != event.timeText() ? event.spanText : nil
        let repeats = hit.repeats ? String(localized: "Repeats") : nil
        let details = [span.map { AttributedString($0) }, repeats.map { AttributedString($0) }, event.location.map { marked($0, .caption) },
                       event.calendarName.map { AttributedString($0) }].compactMap { $0 }
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 10))
        return Button(action: pick) {
            layout {
                VStack(alignment: .leading, spacing: 2) {
                    date(event.start)
                    if event.coversDay {
                        Text(event.timeText()).font(DR.type(.caption)).foregroundStyle(DR.inkSecondary)
                    } else {
                        TimeBadge(event: event, size: .plain)
                    }
                }
                .frame(width: typeSize.isAccessibilitySize ? nil : dateWidth, alignment: .leading)
                VStack(alignment: .leading, spacing: 2) {
                    Text(marked(event.title, .subheadline)).strikethrough(event.isDeclined).font(DR.type(.subheadline))
                    Text(details.dropFirst().reduce(details.first ?? "") { $0 + " · " + $1 })
                        .font(DR.type(.caption)).foregroundStyle(DR.inkSecondary).lineLimit(2)
                }
            }
            .foregroundStyle(isPast || event.isDeclined ? DR.inkSecondary : DR.ink)
            .multilineTextAlignment(.leading)
            .padding(.leading, 12)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .overlay(alignment: .leading) { event.bar(isPast: isPast).frame(width: 4) }
            .padding(.vertical, 8)
            .overlay(alignment: .top) { DR.rule.frame(height: DR.hairline) }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([event.title, event.start.formatted(date: .complete, time: .omitted), span ?? event.timeText(), repeats, event.invitation, event.location, event.calendarName]
            .compactMap { $0 }.joined(separator: ", "))
        .accessibilityHint("Opens the day")
        .accessibilityAddTraits(.isButton)
    }

    /// With the year only when it is another one.
    private func date(_ date: Date) -> some View {
        let format = Date.FormatStyle.dateTime.day().month(.abbreviated)
        let isThisYear = calendar.isDate(date, equalTo: now, toGranularity: .year)
        return Text("\(Text(date.formatted(.dateTime.weekday(.abbreviated)).lowercased()).foregroundStyle(DR.inkSecondary)) \(Text(date.formatted(isThisYear ? format : format.year(.twoDigits))).fontWeight(.medium))")
            .font(DR.type(.footnote))
    }

    /// The letters that were typed stand out.
    private func marked(_ text: String, _ style: Font.TextStyle) -> AttributedString {
        var marked = AttributedString(text)
        for word in words {
            if let range = marked.range(of: word, options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive]) {
                marked[range].font = DR.type(style, .bold)
            }
        }
        return marked
    }
}
