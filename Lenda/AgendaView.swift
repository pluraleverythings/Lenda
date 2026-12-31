import SwiftUI

/// The whole app: one line of header, then the days from the one in focus down, or a week.
/// The year is on a knob in the corner, with the keys beside it.
struct AgendaView: View {
    @ObservedObject var store: CalendarStore
    @State private var reel: Reel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("showsWeek") private var showsWeek = false
    @AppStorage("showsWeekend") private var showsWeekend = true
    @AppStorage("showsWeekList") private var showsWeekList = false
    /// The week made ready while the days show.
    @State private var restingWeek: Int?
    /// Follows `showsWeek` a moment later, because telling every page takes a while.
    @State private var weekIsInSight = false
    /// Set once the days have slid out for the week.
    @State private var daysAreOut = false
    /// Counts the times the week's list was sent back to now.
    @State private var homing = 0
    @State private var pickingDate = false
    @State private var showsMonths = false
    @State private var showsSettings = false
    @State private var showsInvitations = false
    @State private var pickedDate = Date()
    /// The knob's centre, the corner of the screen.
    @State private var corner = CGPoint.zero
    @State private var draft: EventDraft?
    @State private var undoProblem: String?
    /// The day the draft last turned the page to. Scrolling away from it is fine.
    @State private var turnedTo: Int?
    /// The event on its way from the panel to its dial.
    @State private var flight: Flight?
    @Namespace private var keys
    /// While it is open, in the place of the page and its keys.
    @State private var search: EventSearch?
    /// The day of what was picked there, until the week's list has gone to it.
    @State private var picked: Date?
    @Namespace private var headerSpace
    /// What is being pointed out.
    @State private var nudge: Nudge?
    /// Counts the times a week was swiped the wrong way.
    @State private var strayed = 0
    /// How many of those have been answered.
    @State private var answered = 0
    /// The day a swipe through the weeks set out from, while it goes on.
    @State private var swipedFrom: Int?

    init(store: CalendarStore) {
        self.store = store
        _reel = State(initialValue: Reel(position: Double(store.dayIndex(for: store.today)), range: store.dayIndices))
    }

    private var todayIndex: Int { store.dayIndex(for: store.today) }
    /// The day the knob stops at for a week. Back in the one a swipe began in, that is where it was.
    private func day(inSwiped week: Int) -> Int {
        if let swipedFrom, store.weekIndex(for: store.date(at: swipedFrom)) == week { return swipedFrom }
        return store.mainDay(inWeek: week, showsWeekend: weekendIsOut)
    }
    private var topWeek: Int { store.weekIndex(for: store.date(at: reel.topDay)) }
    private var isOnToday: Bool {
        guard !reel.isRunning else { return false }    // the page has yet to follow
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
            // Both stay, one of them out of sight: building either takes long enough to feel.
            ZStack {
                // On its way out it still has something to show.
                DayScroller(reel: reel, isShown: search == nil && !(showsWeek && daysAreOut), swiped: { showsWeek = true }) { DayReel(store: store, reel: reel).environmentObject(store) }    // it is hosted apart
                    .ignoresSafeArea(edges: .bottom)
                    .shown(!showsWeek, from: .leading)
                    .shown(search == nil)
                if let week = showsWeek || daysAreOut ? topWeek : restingWeek {
                    WeekReel(store: store, week: week, showsWeekend: weekendIsOut, showsList: showsWeekList, homing: homing, picked: picked, nudged: nudge == .week, turn: { week in
                        Nudge.week.learnt()
                        if nudge == .week { nudge = nil }
                        reel.move(to: Double(day(inSwiped: week)))
                    }, swiped: { place, isAtRest in
                        let week = Int(place.rounded(.down))
                        if isAtRest {
                            // The page may not have said yet that it is another, and the knob would go back.
                            if place == place.rounded(), week != topWeek { reel.move(to: Double(day(inSwiped: week))) }
                            swipedFrom = nil
                            return reel.follow(swipe: nil)
                        }
                        if swipedFrom == nil { swipedFrom = reel.topDay }
                        let from = Double(day(inSwiped: week)), to = Double(day(inSwiped: week + 1))
                        reel.follow(swipe: from + (to - from) * (place - Double(week)))
                    }, open: { day in
                        reel.move(to: Double(store.dayIndex(for: day.date)))
                        showsWeek = false
                    }, leave: { showsWeek = false }, stray: { strayed += 1 })
                    .equatable()    // or it is worked out again for every step of a scroll
                    .environment(\.isInSight, weekIsInSight)
                    .environmentObject(store)
                    .shown(showsWeek, from: .trailing)
                    .shown(search == nil)
                }
                if let search {
                    SearchResults(store: store, search: search) { date in
                        closeSearch()
                        bringOutWeekend(for: date)
                        if showsWeek { picked = date }
                        show(date)
                    }
                    .id(ObjectIdentifier(search))    // opened again while closing, it is another one
                }
            }
            .task(id: picked) {
                try? await Task.sleep(for: .seconds(1))    // longer than turning to its week takes
                if !Task.isCancelled { picked = nil }
            }
            .task(id: [showsWeek, search == nil]) {
                try? await Task.sleep(for: .seconds(0.3))    // as long as the slide takes
                guard !Task.isCancelled else { return }
                weekIsInSight = showsWeek && search == nil
                daysAreOut = showsWeek
                if !showsWeek { homing += 1 }    // out of sight, ready for next time
            }
            .onChange(of: scenePhase) { old, _ in if old == .background { homing += 1 } }
            // The week out of sight follows once the days have come to rest, or it would hold them up.
            .task(id: reel.topDay) {
                try? await Task.sleep(for: .seconds(0.5))
                if !Task.isCancelled { restingWeek = topWeek }
            }
        }
        .overlay { addBar.frame(maxHeight: .infinity, alignment: .bottom).ignoresSafeArea(.keyboard) }    // fills it, or the keyboard still lifts it
        .task(id: NudgeTime(isQuiet: isQuiet, showsWeek: showsWeek, strayed: strayed)) { await point() }
        .overlay { knob }    // enlarged, it lies over the keys
        .overlay(alignment: .bottom) {
            if let draft {
                EventComposer(store: store, draft: draft) { self.draft = nil }
                    .id(ObjectIdentifier(draft))
                    .transition(reduceMotion ? .opacity : AnyTransition(OutOfAddKey()))
                    .onReceive(draft.objectWillChange.receive(on: RunLoop.main)) { turn(to: draft) }
            }
        }
        .animation(.snappy(duration: 0.25), value: draft == nil)
        .overlay { flying }
        .overlay { if let draft { ListeningGlow(voice: draft.voice) } }
        .accessibilityElement(children: .contain)    // or not hiding it would show what is hidden in it
        .accessibilityAction(.escape) { if search != nil { closeSearch() } }
        .accessibilityHidden(showsSettings)
        // The page stays bright beside its settings, but only to look at. A tap on it closes them.
        .overlay {
            if showsSettings { Color.clear.contentShape(Rectangle()).onTapGesture { showsSettings = false }.accessibilityHidden(true).ignoresSafeArea() }
        }
        .onChange(of: store.wanted) { _, slot in
            guard let slot else { return }
            store.wanted = nil
            compose(at: slot)
        }
        .onChange(of: store.copied) { _, copied in
            guard let copied else { return }
            store.copied = nil
            compose(copy: copied)
        }
        // Up here, so that a page redrawn by a sync doesn't take the screen away mid-edit.
        .sheet(item: Binding { store.opened } set: { if $0 == nil { store.closeOpened() } }) { event in
            EventSheet(store: store, event: event, close: store.closeOpened)
        }
        .sheet(isPresented: $showsInvitations) { InvitationsSheet(store: store) }
        // After any change, once the days have had their turn.
        .task(id: store.revision) {
            try? await Task.sleep(for: .seconds(1))
            if !Task.isCancelled { await store.readInvitations() }
        }
        .sheet(isPresented: $showsSettings) { SettingsSheet(store: store) }
        .modifier(MoveQuestion(store: store))
        // The index, not the date: a new time zone gives the same day another midnight.
        .onChange(of: todayIndex) { old, new in
            // Someone looking at today, or this week, when it rolls over still wants that.
            let oldWeek = store.weekIndex(for: store.date(at: old))
            let leavesWeek = showsWeek && topWeek == oldWeek && oldWeek != store.weekIndex(for: store.today)
            if reel.topDay == old || leavesWeek { reel.move(to: Double(new)) }
            homing += 1
        }
        .sensoryFeedback(.impact(weight: .medium), trigger: reel.isZoomed) { _, isZoomed in isZoomed }
    }

    // MARK: - Pointing out

    private struct NudgeTime: Equatable { let isQuiet, showsWeek: Bool; let strayed: Int }

    /// With nothing going on that words would get in the way of.
    private var isQuiet: Bool {
        draft == nil && search == nil && store.lastChange == nil && store.opened == nil && !reel.isZoomed && !showsSettings && !showsInvitations && !pickingDate && !showsMonths && scenePhase == .active
    }

    /// One thing each time the app comes to rest, or at once what a swipe the wrong way was after.
    private func point() async {
        let hasStrayed = strayed != answered
        answered = strayed
        nudge = nil
        guard isQuiet, !UIAccessibility.isVoiceOverRunning else { return }
        try? await Task.sleep(for: .seconds(hasStrayed ? 0.05 : 2))    // a moment, to start over if it was showing
        guard !Task.isCancelled, let next = hasStrayed ? .week : Nudge.next(inWeek: showsWeek, speaks: VoiceInput.isSupported) else { return }
        nudge = next
        next.said()
        try? await Task.sleep(for: .seconds(4))
        if !Task.isCancelled { nudge = nil }
    }

    // MARK: - Adding

    /// The year in the corner under the thumb. Its cap has the key to add with and today's date.
    private var knob: some View {
        YearKnob(store: store, reel: reel)
            .overlay(alignment: .bottomTrailing) {
                ZStack {
                    KnobCap(isZoomed: reel.isZoomed)
                    // Swiped, it is the knob that is meant, not a key on it.
                    todayKey.highPriorityGesture(capSwipe, including: draft == nil ? .all : .subviews)
                    AddKey(isNudged: nudge == .add, write: { compose() }, speak: { Nudge.add.learnt(); compose(speaking: true) }, finishSpeaking: {
                        // Let go before it was listening: carry on until told to stop.
                        if draft?.voice.state == .listening { draft?.voice.stop() }
                    })
                    // Beside its own, which would otherwise only hear of a finger once that is lifted, and never of a hold.
                    .simultaneousGesture(capSwipe)
                }
            }
            // It stays in place under the panel, because a finger may still be on the key.
            .accessibilityHidden(draft != nil || search != nil)
            .opacity(search == nil ? 1 : 0).allowsHitTesting(search == nil).disabled(search != nil)    // also for a finger already on it
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
            .ignoresSafeArea()    // its centre is the very corner
            .onGeometryChange(for: CGPoint.self) { CGPoint(x: $0.frame(in: .global).maxX, y: $0.frame(in: .global).maxY) } action: { corner = $0 }
    }

    private var capSwipe: some Gesture {
        DragGesture(minimumDistance: AddKey.reach).onChanged { drag in
            guard draft == nil, abs(drag.translation.height) > abs(drag.translation.width) else { return }
            let isUp = drag.translation.height < 0
            if isUp != reel.isZoomed { reel.isZoomed = isUp }
        }
    }

    /// Beside it: what to show. What was added takes their place for a while.
    private var addBar: some View {
        HStack(spacing: 8) {
            Spacer(minLength: 0)
            if draft == nil, let change = store.lastChange {
                undo(change)
            } else {
                // Above the others where the row has no room for it.
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) { inkKey; invitationsKey; showKeys }
                    VStack(alignment: .trailing, spacing: -8) { if store.galendar?.isOn == true { HStack(spacing: 8) { inkKey; invitationsKey } } else { invitationsKey }; HStack(spacing: 8) { showKeys } }
                }
                .buttonStyle(KeyStyle())
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            }
        }
        .overlay(alignment: .topTrailing) {
            ZStack { if let nudge { NudgeLabel(nudge: nudge).transition(.opacity) } }
                .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                .offset(y: -36)
                .animation(.easeOut(duration: 0.25), value: nudge)
        }
        .accessibilityHidden(draft != nil || search != nil)
        .opacity(search == nil ? 1 : 0).allowsHitTesting(search == nil)
        .padding(.leading, 10)
        .padding(.trailing, Knob.outer + 4)
        .padding(.bottom, 8)
        .onChange(of: reel.topDay) { old, _ in
            let date: Date? = switch store.lastChange {
            case .added(let added): added.event.slot.start
            case .moved(let move): move.slot.start
            case .put(let put): put.event.day.start
            case .ticked(let event): event.day.start
            case nil: nil
            }
            if let date, old == store.dayIndex(for: date) { store.forgetChange() }
        }
        .onChange(of: store.lastChange) {
            undoProblem = nil
            // What was just added has to be in sight.
            if let added = store.lastAdded {
                bringOutWeekend(for: added.event.slot.start)
                takeOff(added.event.slot.start)
            }
        }
        // Searching hides it, so its time starts again after that.
        .task(id: search == nil ? store.lastChange : nil) {
            guard search == nil, store.lastChange != nil else { return }
            try? await Task.sleep(for: undoTime)
            if !Task.isCancelled, undoProblem == nil { store.forgetChange() }
        }
        .task(id: search == nil ? undoProblem : nil) {
            guard search == nil, undoProblem != nil else { return }
            try? await Task.sleep(for: undoTime)
            if !Task.isCancelled { store.forgetChange() }
        }
        .sensoryFeedback(.success, trigger: store.lastChange) { $1 != nil }
    }

    @ViewBuilder
    private var invitationsKey: some View {
        if !store.invitations.isEmpty {
            Button { showsInvitations = true } label: {
                BarKey(title: Text(Image(systemName: "envelope")), lamp: DR.accent, count: store.invitations.count).fixedSize()
            }
            .accessibilityLabel("Invitations")
            .accessibilityValue("\(store.invitations.count) to answer")
        }
    }

    @ViewBuilder
    private var inkKey: some View {
        if let galendar = store.galendar, galendar.isOn {
            let day = min(galendar.today, galendar.number(of: store.date(at: reel.topDay)))
            InkKey(galendar: galendar, reel: reel, day: day, centre: corner, showsMonths: $showsMonths) { day in
                reel.finishRun()
                let index = store.dayIndex(for: galendar.date(of: day))
                if index != reel.topDay { reel.move(to: Double(index)) }
            } failed: { store.problem = $0.localizedDescription }
        }
    }

    @ViewBuilder
    private var showKeys: some View {
        if showsWeek {
            Button { showsWeekList.toggle() } label: { BarKey(title: Text("events"), lamp: showsWeekList ? DR.accent : nil).fixedSize() }
                .accessibilityLabel("Events in writing")
                .accessibilityValue(showsWeekList ? "Shown" : "Hidden")
        }
        CalendarKey(store: store, isNudged: nudge == .calendars)
            .menuStyle(.button)    // or the style around it doesn't reach it
    }

    /// Only to a dial that is in sight.
    private func takeOff(_ date: Date) {
        let isInSight = showsWeek ? topWeek == store.weekIndex(for: date) : reel.topDay == store.dayIndex(for: date)
        guard !reduceMotion, isInSight, let start = store.places[.panel], let color = store.outline?.color else { return }
        flight = Flight(start: start, color: color, place: showsWeek ? .week : .day)
        Task {
            try? await Task.sleep(for: .seconds(Flight.duration))
            if draft == nil { store.outline = nil }    // it has landed on its sketch
            flight = nil
        }
    }

    /// What was added, on a curve from the panel to where it was sketched. The place is looked up
    /// all the way, because the dial grows with its list.
    private var flying: some View {
        KeyframeAnimator(initialValue: 0.0, trigger: flight) { way in
            if let flight, let end = store.places[flight.place] {
                let frame = flight.frame(way, to: end)
                RoundedRectangle(cornerRadius: 3).fill(flight.color)
                    .frame(width: frame.width, height: frame.height)
                    .position(x: frame.midX, y: frame.midY)
            }
        } keyframes: { _ in
            MoveKeyframe(0)
            CubicKeyframe(flight == nil ? 0 : 1, duration: Flight.duration)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }

    /// Finding the key takes longer by ear.
    private var undoTime: Duration { .seconds(UIAccessibility.isVoiceOverRunning ? 30 : 8) }

    /// Today's date. Its lamp is lit when you're there.
    private var todayKey: some View {
        Button {
            bringOutWeekend(for: store.today)
            picked = nil
            show(store.today)
            homing += 1
        } label: {
            VStack(spacing: -3) {
                HStack(spacing: 4) {
                    Circle().fill(isOnToday ? DR.accent : DR.unlit).frame(width: 6, height: 6)
                    Text(store.today.formatted(.dateTime.weekday(.abbreviated)).lowercased())
                        .font(.custom("Helvetica Neue", fixedSize: 12))
                }
                DR.numeral(store.today, 28)
            }
            .foregroundStyle(DR.ink)
        }
        .buttonStyle(CapStyle(half: .left))
        .disabled(isOnToday && !(showsWeek && showsWeekList))    // a week's list may have been scrolled away
        .accessibilityLabel("Today")
        .accessibilityValue([store.today.formatted(date: .complete, time: .omitted), isOnToday ? String(localized: "showing") : nil].compactMap { $0 }.joined(separator: ", "))
        .accessibilityShowsLargeContentViewer { Text("Today") }
    }

    private func undo(_ change: CalendarStore.Change) -> some View {
        let done = switch change {
        case .added(let added): String(localized: "Added \(added.event.title)")
        case .moved(let move): String(localized: "Moved \(move.event.title)")
        case .put(let put): put.repeats ? String(localized: "All moved to \(put.calendar.title)") : String(localized: "Moved to \(put.calendar.title)")
        case .ticked(let event): String(localized: "Done: \(event.title)")
        }
        return HStack(spacing: 12) {
            Text(undoProblem ?? done).lineLimit(undoProblem == nil ? 1 : 3)
                .minimumScaleFactor(0.85)
                .foregroundStyle(undoProblem == nil ? DR.ink : DR.error)
            Button {
                do { try store.undo() } catch { undoProblem = error.localizedDescription }
            } label: {
                Text("Undo").fontWeight(.semibold).foregroundStyle(DR.accentInk)
                    .frame(minHeight: 44).contentShape(Rectangle().inset(by: -8))
            }
            .buttonStyle(.plain)
        }
        .font(DR.type(.subheadline))
        .padding(.horizontal, 16)
        .background { RoundedRectangle(cornerRadius: 22).fill(DR.key).shadow(color: .black.opacity(0.25), radius: 5, y: 1) }
    }

    /// At a time that was pointed at, or else on the day in focus.
    private func compose(speaking: Bool = false, at slot: Slot? = nil, copy: NewEvent? = nil) {
        guard search == nil else { return }
        if draft == nil { open(speaking: speaking) }
        guard let draft, slot != nil || copy != nil else { return }
        if let slot { draft.point(at: slot) }
        if let copy { draft.copy(copy, to: store.writableCalendars.first { $0.id == copy.calendarID }) }
        turnedTo = nil
        turn(to: draft)
    }

    private func open(speaking: Bool) {
        reel.finishRun()
        reel.isZoomed = false
        store.forgetChange()
        undoProblem = nil
        // A week marks no other day as the one in focus.
        let day = showsWeek ? store.mainDay(inWeek: topWeek, showsWeekend: showsWeekend) : reel.topDay
        let reader = EventReader(now: store.now(), day: store.date(at: day), calendar: store.calendar)
        let writable = store.writableCalendars
        let draft = EventDraft(reader: reader, calendar: writable.first { !store.hiddenCalendars.contains($0.id) } ?? writable.first,
                               clock: store.now)
        if speaking { draft.voice.start() }
        turnedTo = day
        self.draft = draft
    }

    /// Follows the day being written about, unless a finger is busy with the page.
    private func turn(to draft: EventDraft) {
        let day = store.dayIndex(for: draft.slot.start)
        guard day != turnedTo else { return }
        turnedTo = day
        if day != reel.topDay, !reel.isHeld || reel.isRunning { show(draft.slot.start) }
    }

    // MARK: - Header

    private var header: some View {
        HStack {
            Button {
                reel.finishRun()
                pickedDate = store.date(at: reel.topDay)
                pickingDate = true
            } label: {
                MonthTitle(titles: { [title(short: false), title(short: true)] + (showsWeek ? [title(short: true, withYear: false)] : []) },
                           spoken: { showsWeek ? weekSpan : title(short: false) })
            }
            .accessibilityHint("Choose a date to jump to")
            .popover(isPresented: $pickingDate) { datePicker }

            Spacer(minLength: 0)

            viewSwitch.fixedSize()

            // Where the lens lies, over the rest because it grows across it.
            Color.clear.frame(width: 44, height: 44)
                .matchedGeometryEffect(id: SearchPlace.lens, in: headerSpace)
                .padding(.leading, -8)

            Button { showsSettings = true } label: {
                Image(systemName: "gearshape").font(DR.type(.headline)).foregroundStyle(DR.inkSecondary)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Settings")
            .padding(.leading, -8).padding(.trailing, -12)    // the icon in line with the edge of the page
        }
        .shown(search == nil)
        .matchedGeometryEffect(id: SearchPlace.line, in: headerSpace)
        .overlay {
            SearchBox(search: search, open: openSearch, close: closeSearch)
                .matchedGeometryEffect(id: search == nil ? SearchPlace.lens : .line, in: headerSpace, isSource: false)
                .id(reduceMotion && search != nil)    // another one, which fades in, instead of one that grows
                .disabled(draft != nil)
        }
        .buttonStyle(.plain)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .dynamicTypeSize(...DR.largestLabel)
        .padding(.horizontal, DR.horizontalPadding)
    }

    private enum SearchPlace { case lens, line }

    private func openSearch() {
        reel.finishRun()
        reel.isZoomed = false
        withAnimation(searchMotion) { search = EventSearch() }
    }

    private func closeSearch() { withAnimation(searchMotion) { search = nil } }

    private var searchMotion: Animation { reduceMotion ? .easeInOut(duration: 0.2) : .snappy(duration: 0.3) }

    /// The month or, on a week across two, both. Its dates are printed right below.
    private func title(short: Bool, withYear: Bool = true) -> String {
        guard showsWeek else {
            return store.date(at: reel.dialDay).formatted(.dateTime.month(short ? .abbreviated : .wide).year())
        }
        guard let first = shownDays.first?.date, let last = shownDays.last?.date else { return "" }
        if store.calendar.isDate(first, equalTo: last, toGranularity: .month) {
            return last.formatted(withYear ? .dateTime.month(short ? .abbreviated : .wide).year() : .dateTime.month(.abbreviated))
        }
        // Put together by hand, because an interval across two years names them, asked to or not.
        if !withYear { return [first, last].map { $0.formatted(.dateTime.month(.abbreviated)) }.joined(separator: "–") }
        return Date.IntervalFormatStyle().month(.abbreviated).year().format(first..<last)
    }

    private var shownDays: [DayBucket] {
        store.days(inWeek: topWeek).filter { weekendIsOut || !store.calendar.isDateInWeekend($0.date) }
    }

    /// The week's dates, for those who can't see them on the page.
    private var weekSpan: String {
        guard let first = shownDays.first?.date, let last = shownDays.last?.date else { return "" }
        return Date.IntervalFormatStyle().day().month(.abbreviated).year().format(first..<last)
    }

    /// Two keys side by side, the one in use raised. Pressing "week" again shows or hides the
    /// weekend. Large type has no room for the "day" that is on.
    private var viewSwitch: some View {
        let count = hiddenCount    // takes some working out
        return HStack(spacing: 0) {
            ForEach(typeSize.isAccessibilitySize && !showsWeek ? [true] : [false, true], id: \.self) { isWeek in
                let isOn = showsWeek == isWeek
                Button {
                    if isWeek && showsWeek {
                        showsWeekend = !weekendIsOut
                    } else {
                        showsWeek = isWeek
                    }
                } label: {
                    HStack(spacing: 5) {
                        // Always with room for the lamp and the heavier lettering, so the keys stay put.
                        if isWeek { Circle().fill(weekendIsOut ? DR.accent : DR.unlit).frame(width: 6, height: 6).opacity(isOn ? 1 : 0) }
                        Text(isWeek ? "week" : "day").fontWeight(.medium).hidden()
                            .overlay { Text(isWeek ? "week" : "day").fixedSize().foregroundStyle(isOn ? DR.ink : DR.inkSecondary) }
                        if isWeek && count > 0 {
                            Text(count, format: .number).fontWeight(.bold).foregroundStyle(DR.accentInk).rolls(Double(count))
                        }
                    }
                    .font(DR.type(.footnote, isOn ? .medium : .regular))
                    .padding(.horizontal, 10)
                    .frame(minHeight: 28)
                    .matchedGeometryEffect(id: isWeek, in: keys)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(KeyStyle())
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(isWeek ? "Week view" : "Day view")
                .accessibilityValue(isWeek && isOn ? weekendText : "")
                .accessibilityHint(isWeek && isOn ? "Shows or hides the weekend" : "")
                .accessibilityAddTraits(isOn ? [.isButton, .isSelected] : .isButton)
            }
        }
        .background { if showsWeek || !typeSize.isAccessibilitySize { raisedKey } }
        .animation(reduceMotion ? nil : .snappy(duration: 0.25), value: count)    // makes room for the count
    }

    /// One for both, that slides under the word in use and gives a little on the way.
    private var raisedKey: some View {
        Capsule().fill(DR.key).shadow(color: .black.opacity(0.3), radius: 0.5, y: 0.75)
            .keyframeAnimator(initialValue: CGSize(width: 1, height: 1), trigger: showsWeek && !reduceMotion) { key, size in
                key.scaleEffect(size)
            } keyframes: { _ in
                KeyframeTrack(\.width) { CubicKeyframe(1.16, duration: 0.1); CubicKeyframe(1, duration: 0.18) }
                KeyframeTrack(\.height) { CubicKeyframe(0.8, duration: 0.1); CubicKeyframe(1, duration: 0.18) }
            }
            .matchedGeometryEffect(id: showsWeek, in: keys, isSource: false)
            .animation(reduceMotion ? nil : .snappy(duration: 0.25), value: showsWeek)
    }

    /// How much is on a weekend that is out of sight.
    private var hiddenCount: Int {
        guard showsWeek, !weekendIsOut else { return 0 }
        return Week(days: store.days(inWeek: topWeek), calendar: store.calendar, showsWeekend: false, now: store.now()).hiddenCount
    }

    private var weekendText: String {
        if weekendIsOut { return String(localized: "Weekend shown") }
        return hiddenCount > 0 ? String(localized: "Weekend hidden, with \(hiddenCount) events")
            : String(localized: "Weekend hidden")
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
        // Only the weeks next to this one are there to slide past.
        let isNear = !reduceMotion && !reel.isRunning && (showsWeek ? abs(store.weekIndex(for: date) - topWeek) <= 1 : abs(target - reel.topDay) <= 14)
        if isNear || reduceMotion {
            withAnimation(showsWeek && isNear ? .snappy : nil) { reel.move(to: Double(target), animated: isNear && !showsWeek) }
        } else {
            reel.jump(to: Double(target), taking: 0.6)
        }
    }
}

/// Asks before others are moved or told.
private struct MoveQuestion: ViewModifier {
    @ObservedObject var store: CalendarStore

    func body(content: Content) -> some View {
        let move = store.asking
        let time = move?.slot.start.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).hour().minute()) ?? ""
        content
            // Not a dialog, which points an arrow at what it is attached to: here the whole page.
            .alert("Move \(move?.event.title ?? "") to \(time)?", isPresented: Binding { store.asking != nil } set: { if !$0 { store.asking = nil } }, presenting: move) { move in
                Button(move.grip.repeats ? "Only this one" : "Move") { store.carryOut(move) }
                if move.canTakeLater(in: store.calendar) { Button("This and all later ones") { store.carryOut(move, andLater: true) } }
                Button("Cancel", role: .cancel) {}
            } message: { move in
                let guests = move.grip.hasGuests ? String(localized: "The people invited will be told.") : nil
                let others = move.grip.repeats && !move.canTakeLater(in: store.calendar) ? String(localized: "To move the others too, open the event and choose Edit.") : nil
                if guests != nil || others != nil { Text([guests, others].compactMap { $0 }.joined(separator: " ")) }
            }
            .alert("That didn't work", isPresented: Binding { store.problem != nil } set: { if !$0 { store.problem = nil } }, presenting: store.problem) { _ in
            } message: { Text($0) }
    }
}

/// An event that was added, on its way to its dial.
private struct Flight: Equatable {
    static let duration = 0.35

    let id = UUID()    // the same event twice is two flights
    let start: CGRect
    let color: Color
    let place: CalendarStore.Place

    /// Out to the right first, then in to the dial.
    func frame(_ way: Double, to end: CGRect) -> CGRect {
        let way = CGFloat(way)
        func between(_ a: CGFloat, _ b: CGFloat) -> CGFloat { a + (b - a) * way }
        let width = between(start.width, end.width), height = between(start.height, end.height)
        let x = between(start.midX, end.midX) + 4 * way * (1 - way) * 60, y = between(start.midY, end.midY)
        return CGRect(x: x - width / 2, y: y - height / 2, width: width, height: height)
    }
}

/// Reads the month where only it has to be worked out again as the knob turns.
private struct MonthTitle: View {
    /// From long to short.
    let titles: () -> [String]
    let spoken: () -> String

    var body: some View {
        HStack(spacing: 6) {
            ViewThatFits(in: .horizontal) { ForEach(Array(titles().enumerated()), id: \.offset) { DR.heading($1) } }
            Image(systemName: "chevron.down")
                .font(DR.type(.caption2, .semibold))
                .foregroundStyle(DR.inkSecondary)
        }
        .frame(minHeight: 44)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken())
    }
}

/// Half of the knob's cap: tap to write, hold to speak.
private struct AddKey: View {
    let isNudged: Bool
    let write: () -> Void
    let speak: () -> Void
    let finishSpeaking: () -> Void

    /// How far a finger that holds it can stray. Further is a swipe.
    static let reach: CGFloat = 24

    @GestureState private var isTouched = false
    @State private var isSpeaking = false

    var body: some View {
        ZStack {
            Rectangle().frame(width: 28, height: 4)
            Rectangle().frame(width: 4, height: 28)
        }
            .foregroundStyle(DR.ink)
            // That it listens too.
            .overlay { if VoiceInput.isSupported { Image(systemName: "mic.fill").font(.system(size: 11)).foregroundStyle(DR.inkSecondary).offset(x: 12, y: 13) } }
            .dips(isNudged)
            .onCap(.top, isPressed: isTouched)
            .pressed(isTouched)
            .gesture(DragGesture(minimumDistance: 0)
                .updating($isTouched) { drag, isTouched, _ in
                    isTouched = isSpeaking || hypot(drag.translation.width, drag.translation.height) < Self.reach
                }
                .onEnded { drag in
                    // Sliding off lets go without pressing, like any key.
                    if !isSpeaking, hypot(drag.translation.width, drag.translation.height) < Self.reach { write() }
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

private extension View {
    /// In place either way, but out of sight, reach and VoiceOver unless it is on.
    func shown(_ isOn: Bool, from edge: HorizontalEdge? = nil) -> some View {
        modifier(Shown(isOn: isOn, edge: edge))
    }
}

private struct Shown: ViewModifier {
    let isOn: Bool
    /// Where it slides in from.
    let edge: HorizontalEdge?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let away: CGFloat = isOn || reduceMotion ? 0 : edge == .leading ? -1 : edge == .trailing ? 1 : 0
        Group {
            if edge == nil {
                content.opacity(isOn ? 1 : 0)    // with whatever moves along
            } else {
                content.animation(reduceMotion ? nil : .snappy(duration: 0.3)) { page in
                    page.visualEffect { page, proxy in page.offset(x: away * proxy.size.width) }.opacity(isOn ? 1 : 0)
                }
            }
        }
        .allowsHitTesting(isOn).accessibilityHidden(!isOn)
    }
}

/// A key with a lamp, lit in its colour while what it names is showing.
private struct BarKey: View {
    let title: Text
    let lamp: Color?
    /// How much is out of sight.
    var count = 0
    /// Holding it brings up a list.
    var hasMore = false

    var body: some View {
        HStack(spacing: 6) {
            Circle().fill(lamp ?? DR.unlit).frame(width: 6, height: 6)
            title.foregroundStyle(DR.ink)
            if count > 0 { Text(count, format: .number).fontWeight(.bold).foregroundStyle(DR.accentInk).fixedSize().rolls(Double(count)) }
            if hasMore { Image(systemName: "chevron.up.chevron.down").font(DR.type(.caption2)).foregroundStyle(DR.inkSecondary) }
        }
        .font(DR.type(.footnote))
        .lineLimit(1)
        .minimumScaleFactor(0.85)
        .padding(.horizontal, 10)
        .frame(minHeight: 30)
        .background { Capsule().fill(DR.key).shadow(color: .black.opacity(0.3), radius: 0.5, y: 0.75) }
        .frame(minHeight: 44)
        .contentShape(Rectangle())    // more than what shows, corners too
    }
}

/// Hold for all the calendars. A tap shows or hides the one that was switched last.
private struct CalendarKey: View {
    @ObservedObject var store: CalendarStore
    let isNudged: Bool

    var body: some View {
        let calendars = store.calendars
        let hidden = calendars.filter { store.hiddenCalendars.contains($0.id) }
        if let quick = calendars.first(where: { $0.id == store.quickCalendar })
            // Until one is picked, one with events of your own in it.
            ?? calendars.first(where: { $0.id == store.writableCalendars.first?.id }) ?? calendars.first {
            let isShown = !hidden.contains(quick)
            let others = hidden.count - (isShown ? 0 : 1)
            Menu { list(calendars, anyHidden: !hidden.isEmpty) } label: {
                BarKey(title: Text(quick.title), lamp: isShown ? quick.color : nil, count: others, hasMore: true).dips(isNudged)
            } primaryAction: { store.toggle(quick) }
                .accessibilityLabel("\(quick.title) calendar")
                .accessibilityValue([isShown ? String(localized: "Shown") : String(localized: "Hidden"), others > 0 ? String(localized: "\(others) more hidden") : nil].compactMap { $0 }.joined(separator: ", "))
                .accessibilityHint("Shows or hides it. Hold for all calendars.")
                .menuActionDismissBehavior(.disabled)
        }
    }

    @ViewBuilder
    private func list(_ calendars: [EventCalendar], anyHidden: Bool) -> some View {
        switches(calendars.filter { !$0.isList })
        Section("Reminders") { switches(calendars.filter(\.isList)) }
        if anyHidden { Button("Show all") { store.showAllCalendars() } }
    }

    private func switches(_ calendars: [EventCalendar]) -> some View {
        ForEach(calendars) { calendar in
            Toggle(isOn: Binding { !store.hiddenCalendars.contains(calendar.id) } set: { _ in Nudge.calendars.learnt(); store.toggle(calendar) }) {
                Label { Text(calendar.title) } icon: {
                    // Menus draw symbols in one colour, unless told that this one has its own.
                    Image(uiImage: UIImage(systemName: "circle.fill")!.withTintColor(UIColor(calendar.color), renderingMode: .alwaysOriginal))
                }
            }
        }
    }
}

private extension EventCalendar {
    var color: Color { cgColor.map { Color(cgColor: $0) } ?? DR.inkSecondary }
}

extension EnvironmentValues {
    /// For pages in UIKit containers, where hiding the container leaves them to VoiceOver.
    @Entry var isInSight = true
}

/// Gives a little when pressed. Unlike `.plain` it doesn't fade when disabled, which would
/// put out the lamp just when it should be lit.
struct KeyStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.scaleEffect(configuration.isPressed ? 0.94 : 1).pressed(configuration.isPressed)
    }
}

private struct CapStyle: ButtonStyle {
    let half: CapHalf
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.onCap(half, isPressed: configuration.isPressed).pressed(configuration.isPressed)
    }
}

private extension View {
    /// Down at once, with a click, and back up like something on a spring.
    func pressed(_ isPressed: Bool) -> some View {
        animation(isPressed ? nil : .spring(duration: 0.18, bounce: 0.3), value: isPressed)
            .sensoryFeedback(.impact(flexibility: .rigid, intensity: 0.6), trigger: isPressed) { $1 }
    }
}
