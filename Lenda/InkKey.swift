import SwiftUI

/// Logs a period. A tap brings up the months, to mark any days gone by. Held, ink runs into the days
/// on the year knob from the one in focus, one more with every heartbeat, and a finger that slides
/// along the rim sets how far.
struct InkKey: View {
    let galendar: Galendar
    let reel: Reel
    /// The day in focus, by its number, or today if that has yet to come.
    let day: Int
    /// The centre of the knob on the screen.
    let centre: CGPoint
    @Binding var showsMonths: Bool
    /// Turns the page to that day, which has to be under the hand first.
    let show: (Int) -> Void
    let failed: (Error) -> Void

    private static let beat = 0.55
    @GestureState private var isTouched = false
    @State private var isHeld = false
    /// The finger has set off, and the ink goes where it goes.
    @State private var isSliding = false
    @State private var lub = UIImpactFeedbackGenerator(style: .heavy)
    @State private var dub = UIImpactFeedbackGenerator(style: .soft)

    /// Its drop is full while today is logged.
    private var isLogged: Bool { galendar.days.contains(galendar.today) }

    var body: some View {
        InkDrop(level: isLogged ? 1 : 0).frame(height: 17)
        .padding(.horizontal, 12).frame(minHeight: 30)
        .background { Capsule().fill(DR.key).shadow(color: .black.opacity(0.3), radius: 0.5, y: 0.75) }
        .scaleEffect(isTouched ? 0.94 : 1)
        .frame(minWidth: 44, minHeight: 44)
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .global)
            .updating($isTouched) { _, isTouched, _ in isTouched = true }
            .onChanged(slide)
            .onEnded { drag in
                if isHeld { finish() } else if hypot(drag.translation.width, drag.translation.height) < 24 { showsMonths = true }
            })
        .task(id: isTouched) { await hold() }
        // Taken away by the system, a touch ends without a word, and nothing is logged.
        .onChange(of: isTouched) { if !$1 { Task { if isHeld { cancel() } } } }
        .onDisappear { if isHeld { cancel() } }
        .sensoryFeedback(.impact(flexibility: .rigid, intensity: 0.6), trigger: isTouched) { $1 }
        .accessibilityElement()
        .accessibilityLabel("Log a period")
        .accessibilityValue(isLogged ? "Today is logged" : "Today is not logged")
        .accessibilityHint("Shows the months to choose days in")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { showsMonths = true }
        .accessibilityAction(named: Text(isLogged ? "Take today out" : "Log today")) {
            do { try galendar.toggle(galendar.today) } catch { failed(error) }
        }
        .popover(isPresented: $showsMonths) { PeriodMonths(galendar: galendar) }
    }

    private func hold() async {
        guard isTouched, galendar.problem == nil else { return }
        lub.prepare()
        try? await Task.sleep(for: .seconds(0.35))
        guard !Task.isCancelled else { return }
        show(day)
        isHeld = true
        isSliding = false
        galendar.stroke = .init(origin: day, end: day)
        reel.isZoomed = true
        let reach = galendar.reach(from: day)
        // Until the finger says how far.
        while !Task.isCancelled, isHeld, let stroke = galendar.stroke {
            await heartbeat()
            try? await Task.sleep(for: .seconds(Self.beat))
            guard !Task.isCancelled, !isSliding, stroke.end < reach else { break }
            withAnimation(.easeOut(duration: 0.3)) { galendar.stroke?.end += 1 }
        }
    }

    private func heartbeat() async {
        lub.impactOccurred(intensity: 0.9)
        try? await Task.sleep(for: .seconds(0.13))
        dub.impactOccurred(intensity: 0.7)
    }

    private func slide(_ drag: DragGesture.Value) {
        guard isHeld, let stroke = galendar.stroke else { return }
        // Where it is on the knob.
        let point = CGPoint(x: drag.location.x - centre.x + Knob.box, y: drag.location.y - centre.y + Knob.box)
        if !isSliding { isSliding = hypot(drag.translation.width, drag.translation.height) > 44 }    // no mere drift, because ink jumps to it
        guard isSliding else { return }
        var new = stroke
        new.isAway = hypot(Knob.box - point.x, Knob.box - point.y) > Knob.large + 24
        // The day it began on is under the needle, and this is the one under the finger.
        new.end = stroke.origin + Self.days(at: Knob.along(point))
        guard new != stroke else { return }
        galendar.stroke = new
        dub.impactOccurred(intensity: 0.8)
    }

    /// From the needle on the enlarged knob.
    static func days(at along: CGFloat) -> Int { Int(((along - KnobZoom.needle) / KnobZoom.largeSpacing).rounded()) }

    private func finish() {
        isHeld = false
        reel.isZoomed = false
        do { try galendar.letGo() } catch { failed(error) }
    }

    private func cancel() {
        isHeld = false
        reel.isZoomed = false
        galendar.stroke = nil
    }
}

/// The months, back through what was logged and on through the forecast. Any day that has come
/// can be marked or cleared, and one that is only expected says what it means.
private struct PeriodMonths: View {
    let galendar: Galendar
    @State private var failure: String?
    /// The day to come that was tapped.
    @State private var asked: Int?

    var body: some View {
        let words = words
        VStack(alignment: .leading, spacing: 4) {
            Text(words.title).font(DR.type(.headline, .medium)).foregroundStyle(DR.ink)
                .accessibilityAddTraits(.isHeader)
            Text(failure ?? galendar.problem?.localizedDescription ?? words.note)
                .font(DR.type(.footnote)).foregroundStyle(failure == nil && galendar.problem == nil ? DR.inkSecondary : DR.error)
            DropCalendar(galendar: galendar, marked: galendar.marked) { marked in
                asked = nil
                do {
                    try galendar.mark(marked)
                    failure = nil
                } catch { failure = error.localizedDescription }
            } ask: { day in
                asked = day
                failure = nil
                guard let words = day.flatMap(self.words) else { return }
                AccessibilityNotification.Announcement("\(words.title). \(words.note)").post()
            }
            .disabled(galendar.problem != nil)
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(width: 320)
        .padding(16)
        .presentationCompactAdaptation(.popover)
        .presentationBackground(DR.key)
    }

    private var words: (title: String, note: String) {
        if let asked, let words = words(on: asked) { return words }
        if let next = galendar.nextNote { return (String(localized: "Next period"), next) }
        return (String(localized: "Tap the days of a period"), String(localized: "Or hold the drop key, and ink runs into them."))
    }

    private func words(on day: Int) -> (title: String, note: String)? {
        galendar.meaning(of: day).map {
            ("\($0.start.formatted(.dateTime.weekday().day().month(.abbreviated))) · \($0.title)", $0.location ?? "")
        }
    }
}

/// The system's months with a drop under each day that has come, which fills once the day is marked,
/// and under each to come that is expected, as full as it is likely.
/// `MultiDatePicker` has no room for one.
private struct DropCalendar: UIViewRepresentable {
    let galendar: Galendar
    let marked: Set<DateComponents>
    let mark: (Set<DateComponents>) -> Void
    /// With nothing, once the month is turned.
    let ask: (Int?) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(galendar: galendar) }

    func makeUIView(context: Context) -> UICalendarView {
        let view = UICalendarView()
        view.calendar = .autoupdatingCurrent
        // To the end of a month, with room for the forecast that the first day logged brings. Changed
        // later on, the day that was just tapped would lose its circle.
        let last = galendar.date(of: max(galendar.horizon, galendar.today + 100))
        view.availableDateRange = DateInterval(start: .distantPast, end: (view.calendar.dateInterval(of: .month, for: last)?.end ?? last) - 1)
        view.tintColor = UIColor(Galendar.ink)
        view.delegate = context.coordinator
        view.selectionBehavior = UICalendarSelectionMultiDate(delegate: context.coordinator)
        view.setContentHuggingPriority(.required, for: .vertical)
        return view
    }

    func updateUIView(_ view: UICalendarView, context: Context) {
        context.coordinator.mark = mark
        context.coordinator.ask = ask
        let selection = view.selectionBehavior as? UICalendarSelectionMultiDate
        view.isUserInteractionEnabled = context.environment.isEnabled
        selection?.updateSelectableDates()    // the forecast may have moved
        // Also after one that could not be saved, which goes back.
        guard let selection, Set(selection.selectedDates.compactMap(view.calendar.date)) != Set(marked.compactMap(view.calendar.date)) else { return }
        selection.setSelectedDates(Array(marked), animated: false)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UICalendarView, context: Context) -> CGSize? {
        let width = proposal.width ?? 320
        return uiView.systemLayoutSizeFitting(CGSize(width: width, height: 0), withHorizontalFittingPriority: .required, verticalFittingPriority: .fittingSizeLevel)
    }

    final class Coordinator: NSObject, UICalendarViewDelegate, UICalendarSelectionMultiDateDelegate {
        private let galendar: Galendar
        var mark: (Set<DateComponents>) -> Void = { _ in }
        var ask: (Int?) -> Void = { _ in }

        init(galendar: Galendar) { self.galendar = galendar }

        func calendarView(_ view: UICalendarView, decorationFor day: DateComponents) -> UICalendarView.Decoration? {
            guard let number = view.calendar.date(from: day).map(galendar.number) else { return nil }
            return .customView { [galendar] in
                let drop = UIHostingConfiguration { FillingDrop(galendar: galendar, day: number) }.margins(.all, 0).makeContentView()
                drop.isUserInteractionEnabled = false
                return drop
            }
        }

        func calendarView(_ view: UICalendarView, didChangeVisibleDateComponentsFrom previous: DateComponents) { ask(nil) }

        /// The number of a day that has yet to come.
        private func ahead(_ day: DateComponents) -> Int? {
            Calendar.autoupdatingCurrent.date(from: day).map(galendar.number).flatMap { $0 > galendar.today ? $0 : nil }
        }

        func multiDateSelection(_ selection: UICalendarSelectionMultiDate, canSelectDate day: DateComponents) -> Bool {
            ahead(day).map { galendar.ink(on: $0) > 0 } ?? true
        }

        func multiDateSelection(_ selection: UICalendarSelectionMultiDate, didSelectDate day: DateComponents) {
            guard let ahead = ahead(day) else { return mark(Set(selection.selectedDates)) }
            // It can't be logged yet.
            selection.setSelectedDates(selection.selectedDates.filter { self.ahead($0) == nil }, animated: false)
            ask(ahead)
        }

        func multiDateSelection(_ selection: UICalendarSelectionMultiDate, didDeselectDate: DateComponents) { mark(Set(selection.selectedDates)) }
    }
}

/// Follows what is logged by itself.
private struct FillingDrop: View {
    let galendar: Galendar
    let day: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let isLogged = galendar.days.contains(day), ink = galendar.ink(on: day)
        InkDrop(level: isLogged ? 0 : ink)
            .opacity(day > galendar.today && ink == 0 ? 0 : 1)
            .overlay { InkDrop(level: 1).mask(alignment: .bottom) { Rectangle().scaleEffect(y: isLogged ? 1 : 0, anchor: .bottom) } }
            .frame(height: 16)    // a little more is cut off
            .animation(reduceMotion ? nil : .easeOut(duration: 0.4), value: isLogged)
    }
}

/// The switch for it, and the way to be rid of all that was logged.
struct GalendarSettings: View {
    let galendar: Galendar
    @State private var asks = false
    @State private var failure: String?
    /// Also while it is off.
    @State private var isKept = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Toggle(isOn: Binding { galendar.isOn } set: { galendar.turn(on: $0) }) {
                Text(verbatim: "Galendar").font(DR.type(.body)).foregroundStyle(DR.ink)
            }
            .tint(DR.accentKey)
            Text("Log periods with the drop key, and see when the next are likely. An experiment. What you log stays on this iPhone and in its backups.")
                .font(DR.type(.caption)).foregroundStyle(DR.inkSecondary)
            if let problem = failure ?? galendar.problem?.localizedDescription {
                Text(problem).font(DR.type(.footnote)).foregroundStyle(DR.error)
            }
            if isKept {
                Button { asks = true } label: {
                    Text("Delete all logged days").font(DR.type(.footnote, .medium)).foregroundStyle(DR.error)
                        .frame(minHeight: 44).contentShape(Rectangle())
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .onAppear { isKept = galendar.isKept }
        .alert("Delete all logged days?", isPresented: $asks) {
            Button("Delete", role: .destructive) {
                do {
                    try galendar.deleteAll()
                    failure = nil
                    isKept = false
                } catch { failure = error.localizedDescription }
            }
            Button("Cancel", role: .cancel) {}
        } message: { Text("They can't be brought back.") }
    }
}
