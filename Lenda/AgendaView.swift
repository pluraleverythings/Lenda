import SwiftUI

/// The whole app: one line of header, then the year dial beside the days, from the one in
/// focus down.
struct AgendaView: View {
    @ObservedObject var store: CalendarStore
    @StateObject private var reel: Reel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @AppStorage("showsWeek") private var showsWeek = false
    @AppStorage("showsWeekend") private var showsWeekend = true
    @State private var pickingDate = false
    @State private var pickedDate = Date()
    @State private var draft: EventDraft?
    @State private var undoProblem: String?
    /// The day the draft last turned the page to. Scrolling away from it is fine.
    @State private var turnedTo: Int?

    init(store: CalendarStore) {
        self.store = store
        _reel = StateObject(wrappedValue: Reel(position: Double(store.dayIndex(for: store.today)),
                                               range: store.dayIndices))
    }

    private var todayIndex: Int { store.dayIndex(for: store.today) }
    private var topWeek: Int { store.weekIndex(for: store.date(at: reel.topDay)) }
    private var isOnToday: Bool {
        guard showsWeek else { return abs(reel.position - Double(todayIndex)) < 0.1 }
        return topWeek == store.weekIndex(for: store.today) && (weekendIsOut || !store.calendar.isDateInWeekend(store.today))
    }
    /// Also while an event is being written for it, so that there is a dial to sketch it on.
    private var weekendIsOut: Bool {
        showsWeekend || (draft != nil && turnedTo.map { store.calendar.isDateInWeekend(store.date(at: $0)) } == true)
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            if showsWeek {
                WeekReel(store: store, reel: reel, showsWeekend: weekendIsOut) { day in
                    reel.move(to: Double(store.dayIndex(for: day.date)))
                    showsWeek = false
                }
            } else {
                HStack(spacing: 0) {
                    YearDial(store: store, reel: reel)
                        .zIndex(1)    // its lens lies over the days
                    DayScroller(reel: reel) { DayReel(store: store, reel: reel).environmentObject(store) }
                }
                .ignoresSafeArea(edges: .bottom)
            }
        }
        .overlay(alignment: .bottom) { addBar.ignoresSafeArea(.keyboard) }
        .overlay(alignment: .bottom) {
            if let draft {
                EventComposer(store: store, draft: draft) { self.draft = nil }
                    .id(ObjectIdentifier(draft))
                    .transition(reduceMotion ? .opacity : .move(edge: .bottom))
                    .onReceive(draft.objectWillChange.receive(on: RunLoop.main)) { turn(to: draft) }
            }
        }
        .animation(.snappy(duration: 0.25), value: draft == nil)
        // Up here, so that a page redrawn by a sync doesn't take the screen away mid-edit.
        .sheet(item: Binding { store.opened } set: { if $0 == nil { store.closeOpened() } }) { event in
            EventSheet(store: store, event: event)
        }
        // The index, not the date: a new time zone gives the same day another midnight.
        .onChange(of: todayIndex) { old, new in
            // Someone looking at today, or this week, when it rolls over still wants that.
            let oldWeek = store.weekIndex(for: store.date(at: old))
            let leavesWeek = showsWeek && topWeek == oldWeek && oldWeek != store.weekIndex(for: store.today)
            if reel.topDay == old || leavesWeek { reel.move(to: Double(new)) }
        }
        // A firm click per day under the lens, where each one is a choice.
        .sensoryFeedback(trigger: reel.topDay) { _, _ in
            reel.isZoomed ? .impact(flexibility: .rigid, intensity: 0.8) : .selection
        }
        .sensoryFeedback(.impact(weight: .medium), trigger: reel.isZoomed) { _, isZoomed in isZoomed }
    }

    // MARK: - Adding

    /// The key to add with and, after that, what was added. A week keeps its own key here,
    /// where the thumb is and the text ends.
    private var addBar: some View {
        HStack(alignment: .bottom, spacing: 12) {
            let added = draft == nil ? store.lastAdded : nil
            // Large type has room for only one of the two.
            if showsWeek, added == nil || !typeSize.isAccessibilitySize { weekendKey.fixedSize() }
            if let added { undo(added) }
            Spacer(minLength: 0)
            AddKey(write: { compose() }, speak: { compose(speaking: true) }, finishSpeaking: {
                // Let go before it was listening: carry on until told to stop.
                if draft?.voice.state == .listening { draft?.voice.stop() }
            })
        }
        // It stays in place under the panel, because a finger may still be on the key.
        .accessibilityHidden(draft != nil)
        .padding(.horizontal, DR.horizontalPadding)
        .padding(.bottom, 8)
        .onChange(of: reel.topDay) { old, _ in
            if let added = store.lastAdded, old == store.dayIndex(for: added.event.slot.start) { store.forgetAdded() }
        }
        .onChange(of: store.lastAdded) { _, added in
            // What was just added has to be in sight.
            if let added { bringOutWeekend(for: added.event.slot.start) }
        }
        .sensoryFeedback(.success, trigger: store.lastAdded) { $1 != nil }
    }

    /// Its lamp is lit while the weekend shows. Otherwise it says how much is out of sight.
    private var weekendKey: some View {
        let hidden = Week(days: store.days(inWeek: topWeek), calendar: store.calendar,
                          showsWeekend: weekendIsOut, now: store.now()).hiddenCount
        return Button { withAnimation(reduceMotion ? nil : .snappy(duration: 0.25)) { showsWeekend = !weekendIsOut } } label: {
            HStack(spacing: 7) {
                Circle().fill(weekendIsOut ? DR.accent : DR.rule).frame(width: 6, height: 6)
                Text("weekend").foregroundStyle(DR.ink)
                if hidden > 0 { Text(hidden, format: .number).fontWeight(.bold).foregroundStyle(DR.accentInk) }
            }
            .font(DR.type(.footnote))
            .padding(.horizontal, 14)
            .frame(minHeight: 44)
            .background { Capsule().fill(DR.key).shadow(color: .black.opacity(0.3), radius: 0.5, y: 0.75) }
        }
        .buttonStyle(KeyStyle())
        .dynamicTypeSize(...DR.largestLabel)
        .padding(.bottom, 8)
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(weekendIsOut ? [.isButton, .isSelected] : .isButton)
        .accessibilityLabel("Weekend")
        .accessibilityValue(weekendIsOut ? "Shown" : hidden > 0 ? "Hidden, with \(hidden) \(hidden == 1 ? "event" : "events")" : "Hidden")
    }

    private func undo(_ added: SavedEvent) -> some View {
        HStack(spacing: 12) {
            Text(undoProblem ?? String(localized: "Added \(added.event.title)")).lineLimit(undoProblem == nil ? 1 : 3)
                .minimumScaleFactor(0.85)
                .foregroundStyle(undoProblem == nil ? DR.ink : DR.error)
            Button {
                do { try store.undoAdd() } catch { undoProblem = error.localizedDescription }
            } label: {
                Text("Undo").fontWeight(.semibold).foregroundStyle(DR.accentInk)
                    .frame(minHeight: 44).contentShape(Rectangle().inset(by: -8))
            }
            .buttonStyle(.plain)
        }
        .font(DR.type(.subheadline))
        .padding(.horizontal, 16)
        .background { RoundedRectangle(cornerRadius: 22).fill(DR.key).shadow(color: .black.opacity(0.25), radius: 5, y: 1) }
        .padding(.bottom, 6)
    }

    private func compose(speaking: Bool = false) {
        guard draft == nil else { return }
        store.forgetAdded()
        undoProblem = nil
        // A week marks no other day as the one in focus.
        let day = showsWeek ? store.mainDay(inWeek: topWeek, showsWeekend: showsWeekend) : reel.topDay
        let reader = EventReader(now: store.now(), day: store.date(at: day), calendar: store.calendar)
        let draft = EventDraft(reader: reader, calendar: store.writableCalendars.first, clock: store.now)
        if speaking { draft.voice.start() }
        turnedTo = day
        self.draft = draft
    }

    /// Follows the day being written about, unless a finger is busy with the page.
    private func turn(to draft: EventDraft) {
        let day = store.dayIndex(for: draft.slot.start)
        guard day != turnedTo else { return }
        turnedTo = day
        if day != reel.topDay, !reel.isHeld { show(draft.slot.start) }
    }

    // MARK: - Header

    private var header: some View {
        HStack {
            Button {
                pickedDate = store.date(at: reel.topDay)
                pickingDate = true
            } label: {
                HStack(spacing: 6) {
                    ViewThatFits(in: .horizontal) {
                        Text(title(short: false))
                        Text(title(short: true))
                    }
                    .font(DR.type(.headline)).foregroundStyle(DR.ink)
                    Image(systemName: "chevron.down")
                        .font(DR.type(.caption2, .semibold))
                        .foregroundStyle(DR.inkSecondary)
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .accessibilityLabel(title(short: false))
            .accessibilityHint("Choose a date to jump to")
            .popover(isPresented: $pickingDate) { datePicker }

            Spacer(minLength: 0)

            viewSwitch.fixedSize()

            Button {
                bringOutWeekend(for: store.today)
                show(store.today)
            } label: {
                HStack(spacing: 7) {
                    // Large type needs the width for the month; the key keeps its spoken label.
                    if !typeSize.isAccessibilitySize {
                        Text("today").font(DR.type(.footnote)).foregroundStyle(DR.inkSecondary)
                    }
                    todayKey
                }
                .frame(minWidth: 44, minHeight: 44, alignment: .trailing)
                .contentShape(Rectangle())
            }
            .buttonStyle(KeyStyle())
            .fixedSize()
            .disabled(isOnToday)
            .accessibilityLabel("Today")
            .accessibilityValue(isOnToday ? "Showing today" : "")
        }
        .buttonStyle(.plain)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .dynamicTypeSize(...DR.largestLabel)
        .padding(.horizontal, DR.horizontalPadding)
    }

    /// The month or, on a week, its dates. The year only when it isn't this one, or never if
    /// a week has to be short.
    private func title(short: Bool) -> String {
        guard showsWeek else {
            return store.date(at: reel.topDay).formatted(.dateTime.month(short ? .abbreviated : .wide).year())
        }
        let days = store.days(inWeek: topWeek).filter { weekendIsOut || !store.calendar.isDateInWeekend($0.date) }
        guard let first = days.first?.date, let last = days.last?.date else { return "" }
        // An interval across two years names them whether asked to or not.
        if short { return [first, last].map { $0.formatted(.dateTime.day().month(.abbreviated)) }.joined(separator: "–") }
        let isThisYear = [first, last].contains { store.calendar.isDate($0, equalTo: store.today, toGranularity: .year) }
        let format = Date.IntervalFormatStyle().day().month(.abbreviated)
        return (isThisYear ? format : format.year()).format(first..<last)
    }

    /// Two keys side by side, the one in use raised. Large type has room only for the other.
    private var viewSwitch: some View {
        HStack(spacing: 0) {
            ForEach(typeSize.isAccessibilitySize ? [!showsWeek] : [false, true], id: \.self) { isWeek in
                let isOn = showsWeek == isWeek
                Button { showsWeek = isWeek } label: {
                    Text(isWeek ? "week" : "day").font(DR.type(.footnote, isOn ? .medium : .regular))
                        .foregroundStyle(isOn ? DR.ink : DR.inkSecondary)
                        .padding(.horizontal, 10)
                        .frame(minHeight: 28)
                        .background {
                            if isOn { Capsule().fill(DR.key).shadow(color: .black.opacity(0.3), radius: 0.5, y: 0.75) }
                        }
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel(isWeek ? "Week view" : "Day view")
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
    }

    /// A round key: raised orange when it has somewhere to take you, and at rest with its
    /// lamp lit while today is on top.
    private var todayKey: some View {
        Circle()
            .fill(isOnToday ? DR.key : DR.accent)
            .overlay { if isOnToday { Circle().fill(DR.accent).frame(width: 6, height: 6) } }
            .frame(width: 24, height: 24)
            .shadow(color: .black.opacity(0.3), radius: 0.5, y: 0.75)
    }

    /// Stays open while the days behind it follow, because the month and year wheels
    /// change the date too and shouldn't close it halfway.
    private var datePicker: some View {
        DatePicker("Jump to date", selection: $pickedDate,
                   in: store.date(at: store.dayIndices.lowerBound)...store.date(at: store.dayIndices.upperBound),
                   displayedComponents: .date)
            .datePickerStyle(.graphical)
            .labelsHidden()
            .tint(DR.accentInk)
            .onChange(of: pickedDate) { _, date in
                bringOutWeekend(for: date)
                show(date)
            }
            .frame(width: 320)
            .padding(12)
            .presentationCompactAdaptation(.popover)
            .presentationBackground(DR.key)
    }

    /// For a date that was asked for and has to be in sight.
    private func bringOutWeekend(for date: Date) {
        if showsWeek, store.calendar.isDateInWeekend(date) { showsWeekend = true }
    }

    private func show(_ date: Date) {
        let target = store.dayIndex(for: date)
        // Rolling past hundreds of days is slow and shows nothing useful.
        let isNear = abs(target - reel.topDay) <= 14 && !reduceMotion
        withAnimation(showsWeek && isNear ? .snappy : nil) { reel.move(to: Double(target), animated: isNear) }
    }
}

/// Tap to write, hold to speak.
private struct AddKey: View {
    let write: () -> Void
    let speak: () -> Void
    let finishSpeaking: () -> Void

    @GestureState private var isTouched = false
    @State private var isSpeaking = false

    var body: some View {
        Image(systemName: "plus")
            .font(.system(size: 24, weight: .medium))
            .foregroundStyle(DR.onAccentKey)
            .frame(width: 60, height: 60)
            .background { Circle().fill(DR.accentKey).shadow(color: .black.opacity(0.35), radius: 4, y: 2) }
            .scaleEffect(isTouched ? 0.94 : 1)
            .contentShape(Circle())
            .gesture(DragGesture(minimumDistance: 0)
                .updating($isTouched) { drag, isTouched, _ in
                    isTouched = isSpeaking || hypot(drag.translation.width, drag.translation.height) < 40
                }
                .onEnded { drag in
                    // Sliding off lets go without pressing, like any key.
                    if !isSpeaking, hypot(drag.translation.width, drag.translation.height) < 40 { write() }
                })
            .task(id: isTouched) {
                if isTouched, VoiceInput.isSupported {
                    try? await Task.sleep(for: .seconds(0.35))
                    guard !Task.isCancelled else { return }
                    isSpeaking = true
                    speak()
                } else if isSpeaking {
                    isSpeaking = false
                    finishSpeaking()
                }
            }
            .accessibilityElement()
            .accessibilityLabel("New event")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction(.default, write)
            .accessibilityActions { if VoiceInput.isSupported { Button("Speak a new event", action: speak) } }
    }
}

/// Gives a little when pressed. Unlike `.plain` it doesn't fade when disabled, which would
/// put out the lamp just when it should be lit.
private struct KeyStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.scaleEffect(configuration.isPressed ? 0.96 : 1)
    }
}
