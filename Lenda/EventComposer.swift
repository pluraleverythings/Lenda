import AVFoundation
import SwiftUI

/// Write one line, and see the event it makes before adding it.
struct EventComposer: View {
    let store: CalendarStore
    @ObservedObject var draft: EventDraft
    @ObservedObject private var voice: VoiceInput
    /// Called when the event was added, or thrown away.
    let close: () -> Void

    @FocusState private var isWriting: Bool
    @FocusState private var isNoting: Bool
    @State private var isPicking = false
    @State private var showsNotes = false
    /// The system's screen, for guests.
    @State private var editor: Editor?
    private struct Editor: Identifiable { let id = UUID(); let screen: UIViewController }
    @State private var problem: String?
    /// What an event gets there when nothing is said about alerts.
    @State private var usualAlerts: [Int] = []
    /// What the line said before speaking added to it.
    @State private var written = ""
    /// The line as speaking left it, to notice when it was changed by hand.
    @State private var heard = ""
    @Environment(\.scenePhase) private var scenePhase

    init(store: CalendarStore, draft: EventDraft, close: @escaping () -> Void) {
        self.store = store
        self.draft = draft
        self.close = close
        voice = draft.voice
    }

    private var color: Color { draft.calendar?.cgColor.map(Color.init(cgColor:)) ?? .gray }

    var body: some View {
        Panel(close: close) { content } footer: { keys }
        .onAppear {
            store.isWriting = true
            if draft.copied != nil {
                isPicking = true    // when is all that has to be new
                showsNotes = !draft.notes.isEmpty
            } else if !voice.isOn {
                isWriting = true
            }
        }
        .sheet(item: $editor) { Hosted(controller: $0.screen).ignoresSafeArea().interactiveDismissDisabled() }
        .onDisappear {
            voice.stop()
            store.outline = nil
            store.isWriting = false
        }
        .onChange(of: outline, initial: true) { store.outline = $1 }
        .onChange(of: [draft.calendar?.id, "\(draft.slot.isAllDay)"], initial: true) {
            usualAlerts = store.usualAlerts(in: draft.calendar, isAllDay: draft.slot.isAllDay)
        }
        .onChange(of: isWriting) { _, isWriting in
            guard isWriting else { return }
            isPicking = false
            voice.stop()
        }
        .onChange(of: voice.isOn, initial: true) { _, isOn in
            guard isOn else { return }
            written = draft.line
            heard = draft.line
            isWriting = false
        }
        .onChange(of: voice.text) { _, spoken in
            // The last words can come in when someone is already typing.
            guard !spoken.isEmpty, draft.line == heard else { return }
            heard = written.isEmpty ? spoken : "\(written) \(spoken)"
            draft.line = heard
        }
        .onChange(of: scenePhase) { if $1 == .background { voice.stop() } }
        .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.interruptionNotification).receive(on: RunLoop.main)) { _ in voice.stop() }
        .sensoryFeedback(.impact(weight: .medium), trigger: voice.state) { $1 == .listening }
        .task(id: "\(voice.isOn) \(draft.line)") { await think() }
    }

    private var alerts: [Int] { draft.alerts ?? usualAlerts }

    private var outline: Outline? {
        draft.slot.isAllDay ? nil : Outline(start: draft.slot.start, end: draft.slot.end, color: color)
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 12) {
            line
            Rectangle().fill(DR.rule).frame(height: DR.hairline)
            if voice.isOn { Grille(levels: voice.levels) }
            preview
            if showsNotes {
                TextField("Notes", text: $draft.notes, axis: .vertical).lineLimit(1...5)
                    .font(DR.type(.subheadline)).foregroundStyle(DR.ink)
                    .focused($isNoting)
                    .padding(10)
                    .background { RoundedRectangle(cornerRadius: 8).strokeBorder(DR.unlit) }
            }
            if isPicking {
                SlotPickers(slot: Binding { draft.slot } set: { draft.picked = $0 }, calendar: draft.reader.calendar)
                if draft.repeats != nil { LastDayPicker(repeats: $draft.repeats, start: draft.slot.start, calendar: draft.reader.calendar) }
            }
            if let note = problem ?? voice.problem ?? note {
                Text(note).font(DR.type(.footnote))
                    .foregroundStyle(problem ?? voice.problem == nil ? DR.inkSecondary : DR.error)
            }
        }
    }

    private var keys: some View {
        HStack(spacing: 12) {
            CalendarMenu(calendars: store.writableCalendars, choice: $draft.calendar)
            Spacer(minLength: 0)
            Button("Add", action: add)
                .buttonStyle(MainKeyStyle())
                .disabled(draft.event == nil)
        }
    }

    // MARK: - The line

    private var line: some View {
        HStack(spacing: 4) {
            TextField(voice.state == .listening ? "Listening…" : voice.isOn ? "Getting ready…" : "Lunch with Ana tomorrow at 1", text: $draft.line)
                .font(DR.type(.title3)).foregroundStyle(DR.ink)
                .focused($isWriting)
                .submitLabel(.done)
                .accessibilityLabel("New event")
                .accessibilityHint("Say what and when in one line")
            if VoiceInput.isSupported {
                Button { if voice.isOn { voice.stop() } else { voice.start() } } label: {
                    Image(systemName: voice.isOn ? "stop.fill" : "mic").swaps(voice.isOn)
                        .foregroundStyle(voice.isOn ? DR.accentInk : DR.inkSecondary)
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .disabled(voice.state == .finishing)
                .accessibilityLabel(voice.isOn ? "Stop listening" : "Speak")
            }
            Button(action: close) {
                Image(systemName: "xmark").foregroundStyle(DR.inkSecondary)
                    .frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .accessibilityLabel("Discard")
        }
        .buttonStyle(.plain)
        .font(DR.type(.headline))
        .padding(.trailing, -12)
    }

    // MARK: - The event

    private var preview: some View {
        VStack(alignment: .leading, spacing: 8) {
            if draft.copied != nil { laterKeys }
            // All that can be set by hand, in sight.
            Wrap(spacing: 8, lineSpacing: 2) {
                Button { pick(!isPicking) } label: { SetKey(symbol: "calendar", text: dayText(draft.slot), isOn: isPicking) }
                    .accessibilityLabel("Date: \(dayText(draft.slot))")
                    .accessibilityHint("Opens date and time pickers")
                Button(action: pickTime) {
                    SetKey(symbol: "clock", text: draft.slot.isAllDay ? String(localized: "set a time") : timeText(draft.slot), isOn: isPicking && !draft.slot.isAllDay)
                }
                .accessibilityLabel("Time: \(timeText(draft.slot))")
                .accessibilityHint(draft.slot.isAllDay ? "Gives it a time" : "Opens date and time pickers")
                repeatMenu
                AlertMenu(alerts: alerts, isAllDay: draft.slot.isAllDay, calendar: draft.reader.calendar) { draft.alerts = $0 }
                Button { note(!showsNotes) } label: { SetKey(symbol: "text.alignleft", text: String(localized: "notes"), isOn: showsNotes || !draft.notes.isEmpty) }
                    .accessibilityValue(draft.notes)
                Button(action: invite) { SetKey(symbol: "person.badge.plus", text: String(localized: "invite"), isOn: false) }
                    .disabled(draft.event == nil).opacity(draft.event == nil ? 0.5 : 1)
                    .accessibilityHint("Goes on in the system's own screen, which can invite people")
                alternatives
            }
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                if let event = shown, !event.isAllDay {
                    TimeBadge(event: event, size: .featured)
                        .foregroundStyle(DR.ink)
                        .rolls(event.start.timeIntervalSinceReferenceDate)
                        .background { BadgeShape(color: color, gap: 0) }
                        .background { PlaceMark(place: .panel) }
                } else {
                    Text("all day").font(DR.type(.footnote)).foregroundStyle(DR.ink)
                        .padding(.leading, 9).padding(.trailing, 6).padding(.vertical, 3)
                        .background { BadgeShape(color: color, gap: 0) }
                }
                VStack(alignment: .leading, spacing: 0) {
                    Text(draft.title)
                        .font(DR.type(.subheadline, .medium))
                        .foregroundStyle(draft.line.isEmpty ? DR.inkSecondary : DR.ink)
                    if let detail = shown?.detailText {
                        Text(detail).font(DR.type(.caption)).foregroundStyle(DR.inkSecondary)
                    }
                }
            }
            .accessibilityElement(children: .combine)
        }
        .buttonStyle(.plain)
    }

    /// Where a copy most often goes. Again for one more.
    private var laterKeys: some View {
        Wrap(spacing: 8, lineSpacing: 2) {
            Button { draft.move(by: .day) } label: { SetKey(text: String(localized: "+1 day"), isOn: false) }
            Button { draft.move(by: .weekOfYear) } label: { SetKey(text: String(localized: "+1 week"), isOn: false) }
            Button { draft.move(by: .month) } label: { SetKey(text: String(localized: "+1 month"), isOn: false) }
        }
        .accessibilityValue(dayText(draft.slot))
    }

    private func pick(_ isOn: Bool) {
        isPicking = isOn
        guard isOn else { return }
        isWriting = false
        isNoting = false
        voice.stop()
    }

    private func note(_ isOn: Bool) {
        showsNotes = isOn
        guard isOn else { return }
        isPicking = false
        voice.stop()
        Task { isNoting = true }    // once it is there
    }

    /// An app can't add people itself.
    private func invite() {
        guard let event = draft.event else { return }
        (isWriting, isNoting) = (false, false)
        voice.stop()
        editor = store.editor(for: event) { isSaved in
            editor = nil
            if isSaved { close() }    // or everything is still here
        }.map { Editor(screen: $0) }
        if editor == nil { problem = CalendarWriteError.noCalendar.localizedDescription }
    }

    /// One press gives a whole day a time, at the next full hour if it is today.
    private func pickTime() {
        guard draft.slot.isAllDay else { return pick(!isPicking) }
        let calendar = draft.reader.calendar, now = store.now()
        let hour = calendar.isDate(draft.slot.start, inSameDayAs: now) ? min(23, calendar.component(.hour, from: now) + 1) : 9
        let start = calendar.date(bySettingHour: hour, minute: 0, second: 0, of: draft.slot.start) ?? draft.slot.start
        // On its last day, if there are more.
        let days = calendar.dateComponents([.day], from: draft.slot.start, to: draft.slot.end - 1).day ?? 0
        draft.picked = Slot(start: start, end: (calendar.date(byAdding: .day, value: days, to: start) ?? start) + 3600)
        pick(true)
    }

    private var repeatMenu: some View {
        let rule = draft.repeats.map { Repeats($0.unit, every: $0.every, days: $0.days) }    // whenever it ends
        let usual = [Repeats(.day), Repeats(.week, days: Repeats.weekdays), Repeats(.week), Repeats(.week, every: 2), Repeats(.month), Repeats(.year)]
        return Menu {
            Picker("Repeats", selection: Binding { rule } set: { new in
                draft.repeats = new.map { Repeats($0.unit, every: $0.every, days: $0.days, until: draft.repeats?.until) }
            }) {
                Text("Doesn't repeat").tag(Repeats?.none)
                ForEach(usual + (rule.map { usual.contains($0) ? [] : [$0] } ?? []), id: \.self) { Text($0.text(in: draft.reader.calendar)).tag(Optional($0)) }
            }
            if draft.repeats != nil { Button("Until a day…") { endRepeats() } }
        } label: {
            SetKey(symbol: "repeat", text: draft.repeats?.text(in: draft.reader.calendar) ?? String(localized: "once"), isOn: draft.repeats != nil)
        }
        .accessibilityLabel("Repeats: \(draft.repeats?.text(in: draft.reader.calendar) ?? String(localized: "once"))")
    }

    private func endRepeats() {
        if draft.repeats?.until == nil { draft.repeats?.until = LastDayPicker.standard(from: draft.slot.start, in: draft.reader.calendar) }
        pick(true)
    }

    /// The draft as the agenda will show it.
    private var shown: DayEvent? {
        let slot = draft.slot
        let start = draft.reader.calendar.startOfDay(for: slot.start)
        let end = draft.reader.calendar.date(byAdding: .day, value: 1, to: start) ?? slot.end
        return DayEvent.project(
            SourceEvent(id: "draft", title: draft.title, start: slot.start, end: slot.end, isAllDay: slot.isAllDay,
                        location: draft.place, calendarID: draft.calendar?.id, calendarName: draft.calendar?.title, cgColor: draft.calendar?.cgColor,
                        isReadOnly: false),
            onto: DateInterval(start: start, end: end))
    }

    /// "or 08:00?", for a line that can be read more than one way.
    @ViewBuilder
    private var alternatives: some View {
        let others = draft.alternatives
        if let first = others.first {
            Group {
                if others.count == 1 {
                    Button { draft.picked = first } label: { chip("or \(difference(first))?") }
                } else {
                    Menu {
                        ForEach(others, id: \.self) { slot in
                            Button("\(dayText(slot)), \(timeText(slot))") { draft.picked = slot }
                        }
                    } label: { chip("or \(difference(first))…?") }
                }
            }
            .accessibilityLabel("Could also mean \(others.map { "\(dayText($0)), \(timeText($0))" }.formatted(.list(type: .or)))")
        }
    }

    private func chip(_ text: LocalizedStringKey) -> some View {
        Text(text).font(DR.type(.footnote, .medium)).foregroundStyle(DR.accentInk)
            .padding(.horizontal, 9).frame(minHeight: 28)
            .overlay { Capsule().strokeBorder(DR.accentInk.opacity(0.5)) }
            .contentShape(Rectangle().inset(by: -8))
    }

    /// Only what is different about another way to read it.
    private func difference(_ slot: Slot) -> String {
        let sameDay = draft.reader.calendar.isDate(slot.start, inSameDayAs: draft.slot.start)
        if sameDay { return timeText(slot, short: true) }
        let day = slot.start.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
        let sameTime = slot.isAllDay == draft.slot.isAllDay && (slot.isAllDay || timeText(slot, short: true) == timeText(draft.slot, short: true))
        return sameTime ? day : "\(day), \(timeText(slot, short: true))"
    }

    private func dayText(_ slot: Slot) -> String {
        let calendar = draft.reader.calendar
        let short = Date.FormatStyle.dateTime.weekday(.abbreviated).day().month(.abbreviated)
        let style = calendar.isDate(slot.start, equalTo: store.today, toGranularity: .year) ? short : short.year()
        let date = slot.start.formatted(style)
        if slot.isAllDay, let last = calendar.date(byAdding: .day, value: -1, to: slot.end), last > slot.start {
            return "\(date) – \(last.formatted(style))"
        }
        let today = calendar.startOfDay(for: store.today)
        let days = calendar.dateComponents([.day], from: today, to: calendar.startOfDay(for: slot.start)).day
        return days == 0 ? String(localized: "Today, \(date)") : days == 1 ? String(localized: "Tomorrow, \(date)") : date
    }

    private func timeText(_ slot: Slot, short: Bool = false) -> String {
        if slot.isAllDay { return String(localized: "all day") }
        let start = slot.start.formatted(.clockTime)
        return short ? start : "\(start)–\(slot.end.formatted(.clockTime))"
    }

    /// Something worth knowing before adding it.
    private var note: String? {
        if draft.calendar == nil { return String(localized: "There is no calendar that events can be added to.") }
        if draft.reading.mentionsRepeat, !draft.isCopy, draft.repeats == nil { return String(localized: "Adds this one time. Choose above how often it repeats.") }
        if draft.repeats != nil, draft.repeats?.until == nil, draft.title.range(of: #"\b(until|till\#(draft.reader.wording.map { "|" + $0.until } ?? ""))\b"#, options: [.regularExpression, .caseInsensitive]) != nil {
            return String(localized: "Repeats for ever. Choose above when it ends.")
        }
        if draft.slot.end <= store.now() { return String(localized: "This is in the past.") }
        // Only what was asked for.
        if draft.repeats == nil, let alerts = draft.alerts, !alerts.isEmpty, alerts.allSatisfy({ draft.slot.start - Double($0) * 60 <= store.now() }) {
            return String(localized: "It's too late for that alert.")
        }
        let hours = draft.slot.end.timeIntervalSince(draft.slot.start) / 3600
        if !draft.slot.isAllDay, hours > 12 { return String(localized: "That's \(Int(hours)) hours long.") }
        // Not with itself, once it was added and the panel is on its way out.
        guard !draft.slot.isAllDay, store.lastAdded == nil, let day = store.day(at: store.dayIndex(for: draft.slot.start)) else { return nil }
        let clashes = day.timedEvents.filter { $0.reminder == nil && $0.start < draft.slot.end && $0.end > draft.slot.start }.map(\.title)
        return clashes.isEmpty ? nil : String(localized: "Overlaps \(clashes.formatted())")
    }

    // MARK: - Adding

    private func add() {
        guard let event = draft.event else { return }
        do {
            try store.add(event)
            close()
        } catch {
            problem = error.localizedDescription
            AccessibilityNotification.Announcement(error.localizedDescription).post()
            draft.calendar = store.writableCalendars.first { $0.id == event.calendarID } ?? store.writableCalendars.first
        }
    }

    /// Once the writing pauses: reads it out, and asks the model about what is unclear.
    private func think() async {
        problem = nil
        let line = draft.line
        guard !line.isEmpty else { return }
        try? await Task.sleep(for: .seconds(0.6))
        guard !Task.isCancelled else { return }
        if !draft.isCopy, let hints = await EventHints.hints(for: line), !Task.isCancelled { draft.apply(hints, to: line) }
        guard !Task.isCancelled, !voice.isOn else { return }
        var words = AttributedString([draft.title, dayText(draft.slot), timeText(draft.slot), draft.repeats?.text(in: draft.reader.calendar),
                                      alerts.isEmpty ? nil : String(localized: "alert \(alerts.map { Alert.text($0, isAllDay: draft.slot.isAllDay, calendar: draft.reader.calendar) }.formatted())"), note].compactMap { $0 }.joined(separator: ", "))
        words.accessibilitySpeechAnnouncementPriority = .low
        AccessibilityNotification.Announcement(words).post()
    }
}

/// Grows out of the + that opened it, and goes back into it.
struct OutOfAddKey: Transition {
    func body(content: Content, phase: TransitionPhase) -> some View {
        let isAway = !phase.isIdentity
        content
            .visualEffect { panel, proxy in
                // The screen's corner is where the panel ends, but for the keyboard and the edges of the screen.
                let inset = proxy.safeAreaInsets, key = CapHalf.top.centre
                let x = proxy.size.width + inset.trailing - Knob.inner + key.x
                let y = proxy.size.height + inset.bottom - Knob.inner + key.y
                return panel
                    .scaleEffect(isAway ? 0.08 : 1, anchor: UnitPoint(x: x / proxy.size.width, y: y / proxy.size.height))
            }
            // Solid for most of the way, or the page would show through the lettering.
            .animation(isAway ? .easeIn(duration: 0.2) : .easeOut(duration: 0.08)) { $0.opacity(isAway ? 0 : 1) }
            .allowsHitTesting(!isAway)
    }
}

/// The rim of the screen, lit for as long as the microphone is.
struct ListeningGlow: View {
    @ObservedObject var voice: VoiceInput

    var body: some View {
        ZStack {
            if voice.state == .listening {
                Canvas { context, size in
                    let screen = CGRect(origin: .zero, size: size)
                    // Drawn once, in steps, because a blur this size would cost the phone all the while.
                    for depth in stride(from: 1.0, through: 14, by: 1) {
                        var rim = Path(screen)
                        // About as round as a screen. Square ones just have more light in the corners.
                        rim.addPath(Path(roundedRect: screen.insetBy(dx: depth, dy: depth), cornerRadius: 55 - depth))
                        context.fill(rim, with: .color(DR.accent.opacity(0.08 * (1 - depth / 15))), style: FillStyle(eoFill: true))
                    }
                }
                .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.35), value: voice.state)
        .ignoresSafeArea()
        .allowsHitTesting(false)    // not hidden from VoiceOver as well: that would cover the page for it
    }
}

/// How loud it has been, as the holes of a loudspeaker grille opening up.
private struct Grille: View {
    let levels: [Float]

    var body: some View {
        Canvas { context, size in
            let columns = levels.count, rows = 5
            let step = min(size.width / CGFloat(columns), size.height / CGFloat(rows))
            let left = (size.width - step * CGFloat(columns)) / 2
            for column in 0..<columns {
                for row in 0..<rows {
                    // The middle opens first.
                    let reach = 1 - CGFloat(abs(row - rows / 2)) / 3
                    let open = max(0, min(1, CGFloat(levels[column]) * 1.6 - (1 - reach)))
                    let radius = step * (0.12 + 0.28 * open)
                    let center = CGPoint(x: left + step * (CGFloat(column) + 0.5), y: step * (CGFloat(row) + 0.5))
                    context.fill(Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)),
                                 with: .color(open > 0 ? DR.accent : DR.rule))
                }
            }
        }
        .frame(height: 44)
        .accessibilityHidden(true)
    }
}

private extension Image {
    /// One symbol gives way to the next.
    func swaps(_ isOn: Bool) -> some View { modifier(Swapping(isOn: isOn)) }
}

private struct Swapping: ViewModifier {
    let isOn: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content.contentTransition(reduceMotion ? .opacity : .symbolEffect(.replace)).animation(.snappy(duration: 0.25), value: isOn)
    }
}
