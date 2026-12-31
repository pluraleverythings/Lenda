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

/// The months, with the days that were logged marked. Any day that has come can be marked or cleared.
private struct PeriodMonths: View {
    let galendar: Galendar
    @State private var failure: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Tap the days of a period").font(DR.type(.headline, .medium)).foregroundStyle(DR.ink)
                .accessibilityAddTraits(.isHeader)
            Text(failure ?? galendar.problem?.localizedDescription ?? String(localized: "Or hold the drop key, and ink runs into them."))
                .font(DR.type(.footnote)).foregroundStyle(failure == nil && galendar.problem == nil ? DR.inkSecondary : DR.error)
            DropCalendar(galendar: galendar, marked: galendar.marked) { marked in
                do {
                    try galendar.mark(marked)
                    failure = nil
                } catch { failure = error.localizedDescription }
            }
            .disabled(galendar.problem != nil)
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(width: 320)
        .padding(16)
        .presentationCompactAdaptation(.popover)
        .presentationBackground(DR.key)
    }
}

/// The system's months with a drop under each day that has come, which fills once the day is marked.
/// `MultiDatePicker` has no room for one.
private struct DropCalendar: UIViewRepresentable {
    let galendar: Galendar
    let marked: Set<DateComponents>
    let mark: (Set<DateComponents>) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(galendar: galendar) }

    func makeUIView(context: Context) -> UICalendarView {
        let view = UICalendarView()
        view.calendar = .autoupdatingCurrent
        view.availableDateRange = DateInterval(start: .distantPast, end: galendar.date(of: galendar.today) + 1)    // it takes in the day this falls on
        view.tintColor = UIColor(Galendar.ink)
        view.delegate = context.coordinator
        view.selectionBehavior = UICalendarSelectionMultiDate(delegate: context.coordinator)
        view.setContentHuggingPriority(.required, for: .vertical)
        return view
    }

    func updateUIView(_ view: UICalendarView, context: Context) {
        context.coordinator.mark = mark
        view.isUserInteractionEnabled = context.environment.isEnabled
        // Also after one that could not be saved, which goes back.
        guard let selection = view.selectionBehavior as? UICalendarSelectionMultiDate,
              Set(selection.selectedDates.compactMap(view.calendar.date)) != Set(marked.compactMap(view.calendar.date)) else { return }
        selection.setSelectedDates(Array(marked), animated: false)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UICalendarView, context: Context) -> CGSize? {
        let width = proposal.width ?? 320
        return uiView.systemLayoutSizeFitting(CGSize(width: width, height: 0), withHorizontalFittingPriority: .required, verticalFittingPriority: .fittingSizeLevel)
    }

    final class Coordinator: NSObject, UICalendarViewDelegate, UICalendarSelectionMultiDateDelegate {
        private let galendar: Galendar
        var mark: (Set<DateComponents>) -> Void = { _ in }

        init(galendar: Galendar) { self.galendar = galendar }

        func calendarView(_ view: UICalendarView, decorationFor day: DateComponents) -> UICalendarView.Decoration? {
            guard let number = view.calendar.date(from: day).map(galendar.number), number <= galendar.today else { return nil }
            return .customView { [galendar] in
                let drop = UIHostingConfiguration { FillingDrop(galendar: galendar, day: number) }.margins(.all, 0).makeContentView()
                drop.isUserInteractionEnabled = false
                return drop
            }
        }

        func multiDateSelection(_ selection: UICalendarSelectionMultiDate, didSelectDate: DateComponents) { mark(Set(selection.selectedDates)) }
        func multiDateSelection(_ selection: UICalendarSelectionMultiDate, didDeselectDate: DateComponents) { mark(Set(selection.selectedDates)) }
    }
}

/// Follows what is logged by itself.
private struct FillingDrop: View {
    let galendar: Galendar
    let day: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let isLogged = galendar.days.contains(day)
        InkDrop(level: 0)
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
