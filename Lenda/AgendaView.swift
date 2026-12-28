import SwiftUI

/// The whole app: one line of header, then the year dial beside the days, from the one in
/// focus down.
struct AgendaView: View {
    @ObservedObject var store: CalendarStore
    @StateObject private var reel: Reel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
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
    private var isOnToday: Bool { abs(reel.position - Double(todayIndex)) < 0.1 }

    var body: some View {
        VStack(spacing: 0) {
            header
            HStack(spacing: 0) {
                YearDial(store: store, reel: reel)
                    .zIndex(1)    // its lens lies over the days
                DayScroller(reel: reel) { DayReel(store: store, reel: reel) }
            }
            .ignoresSafeArea(edges: .bottom)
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
        // The index, not the date: a new time zone gives the same day another midnight.
        .onChange(of: todayIndex) { old, new in
            // Someone looking at today when it rolls over still wants today.
            if reel.topDay == old { reel.move(to: Double(new)) }
        }
        // A firm click per day under the lens, where each one is a choice.
        .sensoryFeedback(trigger: reel.topDay) { _, _ in
            reel.isZoomed ? .impact(flexibility: .rigid, intensity: 0.8) : .selection
        }
        .sensoryFeedback(.impact(weight: .medium), trigger: reel.isZoomed) { _, isZoomed in isZoomed }
    }

    // MARK: - Adding

    /// The key to add with and, after that, what was added.
    private var addBar: some View {
        HStack(alignment: .bottom, spacing: 12) {
            if draft == nil, let added = store.lastAdded { undo(added) }
            Spacer(minLength: 0)
            AddKey(write: { compose() }, speak: { compose(speaking: true) }, finishSpeaking: {
                // Let go before it was listening: carry on until told to stop.
                if draft?.voice.state == .listening { draft?.voice.stop() }
            })
            // It stays in place under the panel, because the finger may still be on it.
            .accessibilityHidden(draft != nil)
        }
        .padding(.horizontal, DR.horizontalPadding)
        .padding(.bottom, 8)
        .onChange(of: reel.topDay) { old, _ in
            if let added = store.lastAdded, old == store.dayIndex(for: added.event.slot.start) { store.forgetAdded() }
        }
        .sensoryFeedback(.success, trigger: store.lastAdded) { $1 != nil }
    }

    private func undo(_ added: SavedEvent) -> some View {
        HStack(spacing: 12) {
            Text(undoProblem ?? String(localized: "Added \(added.event.title)")).lineLimit(undoProblem == nil ? 1 : 3)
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
        let reader = EventReader(now: store.now(), day: store.date(at: reel.topDay), calendar: store.calendar)
        let draft = EventDraft(reader: reader, calendar: store.writableCalendars.first, clock: store.now)
        if speaking { draft.voice.start() }
        turnedTo = reel.topDay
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
                    Text(store.date(at: reel.topDay).formatted(.dateTime.month(.wide).year()))
                        .font(DR.type(.headline)).foregroundStyle(DR.ink)
                    Image(systemName: "chevron.down")
                        .font(DR.type(.caption2, .semibold))
                        .foregroundStyle(DR.inkSecondary)
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .accessibilityHint("Choose a date to jump to")
            .popover(isPresented: $pickingDate) { datePicker }

            Spacer()

            Button { show(store.today) } label: {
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
            .onChange(of: pickedDate) { _, date in show(date) }
            .frame(width: 320)
            .padding(12)
            .presentationCompactAdaptation(.popover)
            .presentationBackground(DR.key)
    }

    private func show(_ date: Date) {
        let target = store.dayIndex(for: date)
        // Rolling past hundreds of days is slow and shows nothing useful.
        reel.move(to: Double(target), animated: abs(target - reel.topDay) <= 14 && !reduceMotion)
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
