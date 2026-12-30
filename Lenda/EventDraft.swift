import SwiftUI

/// The event being written. The line, the pickers and the model all work on this one, and
/// what it says here is exactly what gets saved.
@MainActor
final class EventDraft: ObservableObject {
    private(set) var reader: EventReader
    private let clock: () -> Date
    let voice = VoiceInput()
    @Published var calendar: EventCalendar?
    @Published var line = "" { didSet { if line != oldValue { lineChanged() } } }
    /// Named by the model.
    @Published private var location: String?
    @Published private(set) var reading: Reading
    /// Set by hand, and what the line said then.
    @Published private var pick: (slot: Slot, over: Slot)?

    /// Set by hand. It holds while the line says what it said then, so that a word half written
    /// ("Drinks with fri") only hides it. A length without a time is counted from it.
    var picked: Slot? {
        get {
            guard let pick else { return nil }
            if pick.over == reading.slot { return pick.slot }
            guard let length = reading.length, !reading.saysDay, !pick.slot.isAllDay else { return nil }
            return Slot(start: pick.slot.start, end: pick.slot.start + length)
        }
        set { pick = newValue.map { ($0, reading.slot) } }
    }

    /// Set by hand, and what the line said then.
    @Published private var repeatPick: (repeats: Repeats?, over: Repeats?)?

    /// Set by hand, it holds until the line says something else about it. It never ends before it starts.
    var repeats: Repeats? {
        get {
            var repeats = reading.repeats
            if let repeatPick, repeatPick.over == repeats { repeats = repeatPick.repeats }
            guard let rule = repeats, let until = rule.until else { return repeats }
            repeats?.until = max(until, reader.calendar.startOfDay(for: rule.first(from: picked ?? reading.slot, in: reader.calendar).start))
            return repeats
        }
        set { repeatPick = (newValue, reading.repeats) }
    }

    /// Set by hand, for a time or for whole days, and what the line said then.
    @Published private var alertPick: (alerts: [Int], isAllDay: Bool, over: [Int]?)?

    /// Set by hand or said in the line. Nil for what is usual.
    var alerts: [Int]? {
        get {
            let isAllDay = slot.isAllDay
            // None is none for either.
            if let alertPick, alertPick.over == reading.alerts, alertPick.isAllDay == isAllDay || alertPick.alerts.isEmpty { return alertPick.alerts }
            return reading.alerts?.map { Alert.said($0, isAllDay: isAllDay) }
        }
        set { alertPick = newValue.map { ($0, slot.isAllDay, reading.alerts) } }
    }

    @Published var notes = ""
    /// The event this is another one like. Its name is taken as it is, for as long as it is left alone.
    private(set) var copied: NewEvent?
    var isCopy: Bool { copied.map { $0.title == line } ?? false }

    /// Starts out as another event like one there is, on the same calendar if that takes events.
    func copy(_ event: NewEvent, to calendar: EventCalendar?) {
        copied = event
        line = event.title
        point(at: event.slot)
        repeats = nil
        alerts = event.alerts
        notes = event.notes ?? ""
        self.calendar = calendar ?? self.calendar
    }

    /// Moves it on by a day, a week or a month, at the same hours.
    func move(by unit: Calendar.Component) {
        let calendar = reader.calendar, slot = slot
        // Both ends by as many days, or a month could change how long it takes.
        guard let next = calendar.date(byAdding: unit, value: 1, to: slot.start),
              let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: slot.start), to: calendar.startOfDay(for: next)).day,
              let end = calendar.date(byAdding: .day, value: days, to: slot.end) else { return }
        picked = Slot(start: next, end: end, isAllDay: slot.isAllDay)
    }

    /// The model's idea of when, and the title without the words it came from.
    private var hinted: (slot: Slot, title: String)?

    init(reader: EventReader, calendar: EventCalendar?, clock: (() -> Date)? = nil) {
        self.clock = clock ?? { reader.now }
        self.reader = reader
        self.calendar = calendar
        reading = reader.read("")
    }

    var slot: Slot {
        let slot = picked ?? reading.slot
        return repeats?.first(from: slot, in: reader.calendar) ?? slot
    }

    /// Moves it to a time pointed at on a dial, and what is written from here on to that day.
    func point(at slot: Slot) {
        reader.day = reader.calendar.startOfDay(for: slot.start)
        reading = reader.read(line)
        picked = slot
    }

    /// The other ways to read the line. Empty when it is clear, or set by hand.
    var alternatives: [Slot] {
        guard !isCopy else { return [] }
        let all = [reading.slot] + reading.alternatives + (hinted.map { [$0.slot] } ?? [])
        return all.count > 1 && all.contains(slot) ? all.filter { $0 != slot } : []
    }

    var title: String {
        if isCopy, let copied { return copied.title }
        let rest = location.flatMap { title(fullTitle, without: $0) } ?? fullTitle
        return rest.isEmpty ? String(localized: "New event") : rest
    }

    private var fullTitle: String {
        hinted.flatMap { $0.slot == picked && !$0.title.isEmpty ? $0.title : nil } ?? reading.title
    }

    var event: NewEvent? {
        guard let calendar, !line.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
        return NewEvent(title: title, slot: slot, location: place, calendarID: calendar.id, repeats: repeats, alerts: alerts,
                        notes: notes.isEmpty ? nil : notes, url: copied?.url)
    }

    /// Only once it has moved out of the title.
    var place: String? { location.flatMap { title(fullTitle, without: $0) == nil ? nil : $0 } ?? copied?.location }

    private func lineChanged() {
        reader.now = clock()
        let new = reader.read(line)
        if let hinted, hinted.slot == picked { pick = nil }
        reading = new
        location = nil
        hinted = nil
    }

    /// Nil when the title doesn't end in "at" that place.
    private func title(_ title: String, without place: String) -> String? {
        title.range(of: #"\s+(?:(?:at|in|@)\s+\#(reader.wording.map { "|" + $0.toPlace } ?? ""))\#(NSRegularExpression.escapedPattern(for: place))$"#,
                    options: [.regularExpression, .caseInsensitive]).map { title.replacingCharacters(in: $0, with: "") }
    }

    // MARK: - Help from the model

    /// What a model makes of a line. Both phrases are copied from it word for word.
    struct Hints: Equatable {
        var place: String?
        var when: String?
        /// `when` in words the reader knows.
        var whenPlainly: String?
    }

    /// A model can be wrong. So it only names words that are in the line, and a time it makes
    /// out of words the reader didn't understand is offered, never filled in.
    func apply(_ hints: Hints, to source: String) {
        guard source == line else { return }    // written on since
        if let when = hints.when, let plainly = hints.whenPlainly, !reader.read(when).title.isEmpty,
           let range = line.range(of: when, options: .caseInsensitive) {
            let new = reader.read(line.replacingCharacters(in: range, with: plainly))
            if new.saysDay || new.saysTime, new.slot != reading.slot {
                hinted = (new.slot, reader.read(line.replacingCharacters(in: range, with: " ")).title)
            }
        }
        if let place = hints.place?.trimmingCharacters(in: .whitespaces), place.count > 1,
           let range = line.range(of: place, options: .caseInsensitive) {
            location = String(line[range])
        } else if hinted != nil {
            objectWillChange.send()
        }
    }
}
