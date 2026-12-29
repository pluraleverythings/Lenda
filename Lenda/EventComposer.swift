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
    @State private var isPicking = false
    @State private var problem: String?
    @State private var height: CGFloat = 230
    @State private var pull = PullDown()
    /// What the line said before speaking added to it.
    @State private var written = ""
    /// The line as speaking left it, to notice when it was changed by hand.
    @State private var heard = ""
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.scenePhase) private var scenePhase

    init(store: CalendarStore, draft: EventDraft, close: @escaping () -> Void) {
        self.store = store
        self.draft = draft
        self.close = close
        voice = draft.voice
    }

    private var color: Color { draft.calendar?.cgColor.map(Color.init(cgColor:)) ?? .gray }

    var body: some View {
        // Longer than its room only when large type leaves too little above the keyboard.
        ScrollView {
            content.background {
                GeometryReader { proxy in Color.clear.onChange(of: proxy.size.height, initial: true) { height = $1 } }
            }
            .pulls(pull, close: close)
        }
        .frame(maxHeight: height)
        .background {
            UnevenRoundedRectangle(topLeadingRadius: 18, topTrailingRadius: 18)
                .fill(DR.key)
                .shadow(color: .black.opacity(0.22), radius: 10, y: -2)
                .ignoresSafeArea()
        }
        .pulled(by: pull)
        .onAppear { if !voice.isOn { isWriting = true } }
        .onDisappear {
            voice.stop()
            store.outline = nil
        }
        .onChange(of: outline, initial: true) { store.outline = $1 }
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

    private var outline: Outline? {
        draft.slot.isAllDay ? nil : Outline(start: draft.slot.start, end: draft.slot.end, color: color)
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 12) {
            line
            Rectangle().fill(DR.rule).frame(height: DR.hairline)
            if voice.isOn { Grille(levels: voice.levels) }
            preview
            if isPicking { pickers }
            if let note = problem ?? voice.problem ?? note {
                Text(note).font(DR.type(.footnote))
                    .foregroundStyle(problem ?? voice.problem == nil ? DR.inkSecondary : DR.error)
            }
            HStack(spacing: 12) {
                calendars
                Spacer(minLength: 0)
                Button("Add", action: add)
                    .buttonStyle(AddKeyStyle())
                    .disabled(draft.event == nil)
            }
        }
        .padding(.horizontal, DR.horizontalPadding)
        .padding(.vertical, 14)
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
            let days = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6)) : AnyLayout(HStackLayout(spacing: 10))
            days {
                Button {
                    isPicking.toggle()
                    if isPicking {
                        isWriting = false
                        voice.stop()
                    }
                } label: {
                    HStack(spacing: 5) {
                        Text(dayText(draft.slot)).font(DR.type(.subheadline, .semibold)).foregroundStyle(DR.ink)
                        Image(systemName: isPicking ? "chevron.up" : "chevron.down").swaps(isPicking).font(DR.type(.caption2, .semibold))
                            .foregroundStyle(DR.inkSecondary)
                    }
                    .frame(minHeight: 32).contentShape(Rectangle().inset(by: -6))
                }
                .accessibilityLabel("When: \(dayText(draft.slot)), \(timeText(draft.slot))")
                .accessibilityHint("Opens date and time pickers")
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
        if draft.reading.repeats { return String(localized: "Adds this one time. Repeating events aren't supported yet.") }
        if draft.slot.end <= store.now() { return String(localized: "This is in the past.") }
        let hours = draft.slot.end.timeIntervalSince(draft.slot.start) / 3600
        if !draft.slot.isAllDay, hours > 12 { return String(localized: "That's \(Int(hours)) hours long.") }
        // Not with itself, once it was added and the panel is on its way out.
        guard !draft.slot.isAllDay, store.lastAdded == nil, let day = store.day(at: store.dayIndex(for: draft.slot.start)) else { return nil }
        let clashes = day.timedEvents.filter { $0.start < draft.slot.end && $0.end > draft.slot.start }.map(\.title)
        return clashes.isEmpty ? nil : String(localized: "Overlaps \(clashes.formatted())")
    }

    // MARK: - By hand

    private var pickers: some View {
        VStack(spacing: 4) {
            Toggle("All day", isOn: Binding(get: { draft.slot.isAllDay }, set: setAllDay))
            DatePicker("Starts", selection: Binding(get: { draft.slot.start }, set: setStart),
                       displayedComponents: draft.slot.isAllDay ? .date : [.date, .hourAndMinute])
            DatePicker("Ends", selection: Binding(get: { shownEnd(draft.slot) }, set: setEnd), in: draft.slot.start...,
                       displayedComponents: draft.slot.isAllDay ? .date : [.date, .hourAndMinute])
        }
        .font(DR.type(.subheadline)).foregroundStyle(DR.ink)
        .tint(DR.accentInk)
    }

    /// A whole day ends at the midnight after it, but nobody would call it that.
    private func shownEnd(_ slot: Slot) -> Date { slot.isAllDay ? max(slot.start, slot.end - 1) : slot.end }

    private func midnight(after date: Date) -> Date {
        let calendar = draft.reader.calendar
        return calendar.startOfDay(for: calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: date)) ?? date)
    }

    private func setAllDay(_ isAllDay: Bool) {
        let calendar = draft.reader.calendar, slot = draft.slot
        if isAllDay {
            draft.picked = Slot(start: calendar.startOfDay(for: slot.start), end: midnight(after: slot.end - 1), isAllDay: true)
        } else {
            let start = calendar.date(bySettingHour: 9, minute: 0, second: 0, of: slot.start) ?? slot.start
            draft.picked = Slot(start: start, end: start + 3600)
        }
    }

    /// Moves the whole event.
    private func setStart(_ date: Date) {
        let calendar = draft.reader.calendar, slot = draft.slot
        if slot.isAllDay {
            let start = calendar.startOfDay(for: date)
            let days = calendar.dateComponents([.day], from: slot.start, to: slot.end).day ?? 1
            draft.picked = Slot(start: start, end: calendar.date(byAdding: .day, value: max(1, days), to: start) ?? midnight(after: start), isAllDay: true)
        } else {
            draft.picked = Slot(start: date, end: date + slot.end.timeIntervalSince(slot.start))
        }
    }

    private func setEnd(_ date: Date) {
        draft.picked = Slot(start: draft.slot.start, end: draft.slot.isAllDay ? midnight(after: date) : max(date, draft.slot.start),
                            isAllDay: draft.slot.isAllDay)
    }

    // MARK: - Which calendar, and adding

    private var calendars: some View {
        Menu {
            Picker("Calendar", selection: Binding(get: { draft.calendar?.id }, set: { id in
                draft.calendar = store.writableCalendars.first { $0.id == id }
            })) {
                ForEach(store.writableCalendars) { Text($0.title).tag(Optional($0.id)) }
            }
        } label: {
            HStack(spacing: 7) {
                Circle().fill(color).frame(width: 9, height: 9)
                Text(draft.calendar?.title ?? String(localized: "No calendar")).lineLimit(1)
                Image(systemName: "chevron.up.chevron.down").font(DR.type(.caption2)).foregroundStyle(DR.inkSecondary)
            }
            .font(DR.type(.subheadline)).foregroundStyle(DR.ink)
            .frame(minHeight: 44).contentShape(Rectangle())
        }
        .accessibilityLabel("Calendar")
        .accessibilityValue(draft.calendar?.title ?? "None")
    }

    private func add() {
        guard let event = draft.event else { return }
        do {
            try store.add(event)
            close()
        } catch {
            problem = error.localizedDescription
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
        if let hints = await EventHints.hints(for: line), !Task.isCancelled { draft.apply(hints, to: line) }
        guard !Task.isCancelled, !voice.isOn else { return }
        var words = AttributedString([draft.title, dayText(draft.slot), timeText(draft.slot), note].compactMap { $0 }.joined(separator: ", "))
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

/// The one key to press.
private struct AddKeyStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(DR.type(.headline, .semibold))
            .foregroundStyle(isEnabled ? DR.onAccentKey : DR.inkSecondary)
            .padding(.horizontal, 22).frame(minHeight: 44)
            .background(isEnabled ? DR.accentKey : DR.rule, in: Capsule())
            .shadow(color: .black.opacity(0.3), radius: 0.5, y: 0.75)
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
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
