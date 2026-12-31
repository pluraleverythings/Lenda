import EventKitUI
import SwiftUI

/// Everything about an event on the system's own screen: notes, people, alerts, editing and
/// deleting. It is also the only way for an app to answer an invitation. Its keys are spread over
/// the top and the bottom, so they are taken off it and listed here, to be shown in one row.
final class EventScreen: UINavigationController, ObservableObject {
    /// One of the system's, which does the work.
    struct Key: Identifiable {
        let id: ObjectIdentifier
        let title: String
        var isDestructive = false
        /// The answer that was given.
        var isChosen = false
        var isEnabled = true
        /// What a question is asked from, so it has to be where the key is.
        var view: UIView?
        let press: () -> Void
    }

    @Published private(set) var keys: [Key] = []
    /// Those that answer an invitation.
    var replies: [Key] { keys.filter { $0.view != nil && !$0.isDestructive } }
    private var closer: Closer?
    private var watches: [NSKeyValueObservation] = []
    private var takesBar = false

    convenience init(event: EKEvent, close: @escaping (_ isAnswered: Bool) -> Void) {
        let screen = Screen()
        screen.event = event
        screen.allowsEditing = true
        screen.allowsCalendarPreview = true
        self.init(rootViewController: screen)
        closer = Closer(close: close)
        screen.delegate = closer
        // They come and go once the event is read, and when it is changed.
        let update = { [weak self, weak screen] in
            MainActor.assumeIsolated { if let self, let screen { self.takeKeys(of: screen) } }
        }
        screen.barChanged = update
        watches = [screen.navigationItem.observe(\.leftBarButtonItem) { _, _ in update() },
                   screen.navigationItem.observe(\.rightBarButtonItem) { _, _ in update() }]
    }

    /// Only those it knows. In another iOS they could be made differently, and then stay where they are.
    private func takeKeys(of screen: UIViewController) {
        func does(_ item: UIBarButtonItem, _ name: String) -> Bool { item.action.map(NSStringFromSelector)?.hasPrefix(name) == true }
        var keys: [Key] = []
        for item in (screen.navigationItem.leftBarButtonItems ?? []) + (screen.navigationItem.rightBarButtonItems ?? []) {
            if does(item, "edit"), let action = item.action {
                item.isHidden = true
                keys.append(Key(id: ObjectIdentifier(item), title: String(localized: "Edit"), isEnabled: item.isEnabled) { UIApplication.shared.sendAction(action, to: item.target, from: item, for: nil) })
            } else if does(item, "done") {
                item.isHidden = true    // Close is always there
            }
        }
        let items = screen.toolbarItems ?? [], buttons = items.compactMap { $0.customView as? UIButton }
            .filter { $0.configuration?.title != nil && $0.allControlEvents.contains(.touchUpInside) && !$0.showsMenuAsPrimaryAction }
        takesBar = buttons.count == items.count
        if takesBar {
            keys += buttons.map { button in
                Key(id: ObjectIdentifier(button), title: button.configuration?.title ?? "",
                    isDestructive: button.configuration?.baseForegroundColor == .systemRed, isChosen: button.isSelected, isEnabled: button.isEnabled, view: button) {
                    button.sendActions(for: .touchUpInside)
                }
            }
        }
        setToolbarHidden(items.isEmpty, animated: false)
        self.keys = keys
    }

    /// Not of a screen that is opened from it.
    private var hidesBar: Bool { takesBar && viewControllers.count == 1 }

    /// The system's screen brings its bar out by itself.
    override func setToolbarHidden(_ hidden: Bool, animated: Bool) { super.setToolbarHidden(hidden || hidesBar, animated: animated) }
    override var isToolbarHidden: Bool {
        get { super.isToolbarHidden }
        set { super.isToolbarHidden = newValue || hidesBar }
    }

    /// What is on the bar can't be observed.
    private final class Screen: EKEventViewController {
        var barChanged = {}
        override var toolbarItems: [UIBarButtonItem]? { didSet { barChanged() } }
        override func setToolbarItems(_ items: [UIBarButtonItem]?, animated: Bool) {
            super.setToolbarItems(items, animated: animated)
            barChanged()
        }
    }

    /// Apart from the screen, because the system's holds on to its delegate and neither
    /// would ever go away.
    private final class Closer: NSObject, EKEventViewDelegate {
        let close: (Bool) -> Void
        init(close: @escaping (Bool) -> Void) { self.close = close }

        /// Done, answered or deleted.
        func eventViewController(_ controller: EKEventViewController, didCompleteWith action: EKEventViewAction) { close(action == .responded) }
    }
}

/// The system's screen to change an event, or to write one that isn't there yet.
final class EditScreen: EKEventEditViewController, EKEventEditViewDelegate {
    private var close: (String?) -> Void = { _ in }

    convenience init(event: EKEvent, store: EKEventStore, close: @escaping (String?) -> Void) {
        self.init(nibName: nil, bundle: nil)
        eventStore = store
        self.event = event
        self.close = close
        editViewDelegate = self
    }

    func eventEditViewController(_ controller: EKEventEditViewController, didCompleteWith action: EKEventEditViewAction) {
        close(action == .saved ? controller.event?.calendar?.calendarIdentifier ?? "" : nil)
    }
}

/// Shows a controller that was made elsewhere.
struct Hosted: UIViewControllerRepresentable {
    let controller: UIViewController
    func makeUIViewController(context: Context) -> UIViewController { controller }
    func updateUIViewController(_ controller: UIViewController, context: Context) {}
}

/// The sheet with that screen, or a word on why there is none.
struct EventSheet: View {
    let store: CalendarStore
    let event: DayEvent
    let close: () -> Void

    @State private var screen: UIViewController?
    @State private var isMissing = false

    var body: some View {
        VStack(spacing: 0) {
            // Coloured where it can be changed, and grey where it can only be read. Never over the
            // page: another process draws that, and iOS 27 gives it no touches while it is covered.
            if isEditable { DR.accent.frame(height: 6) }
            if let screen {
                Hosted(controller: screen).ignoresSafeArea()
            } else {
                Group {
                    if isMissing {
                        ContentUnavailableView("This event has changed", systemImage: "calendar",
                                               description: Text("It was moved or removed. Open it again from its day."))
                    }
                }
                .frame(maxHeight: .infinity)
            }
            if !isEditable { bar }
        }
        .background(Color(.systemGroupedBackground))
        // Its own keys close it, and ask before they lose what was changed. Nobody else can tell.
        .interactiveDismissDisabled(isEditable)
        .onAppear {
            guard screen == nil else { return }
            screen = store.screen(for: event) { [close] in close() }    // not self, which holds the screen
            isMissing = screen == nil
        }
    }

    private var isEditable: Bool { screen is EditScreen }

    private var bar: some View {
        Group {
            if let screen = screen as? EventScreen { EventKeys(screen: screen, close: close) } else { CloseKey(close: close) }
        }
        .padding(.horizontal, DR.horizontalPadding).padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .trailing)
        .contentShape(Rectangle())
        // The edge of the screen is too close for the sheet's own pull to get far enough. The
        // event itself can't be pulled at all: it is drawn by another process.
        .highPriorityGesture(DragGesture(minimumDistance: 10, coordinateSpace: .global).onEnded {
            if PullDown.isAway(distance: $0.translation.height, speed: $0.velocity.height, height: 80) { close() }
        })
    }
}

/// All there is to do with the event, in one row.
private struct EventKeys: View {
    @ObservedObject var screen: EventScreen
    let close: () -> Void

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 0) {
                keys
                CloseKey(close: close).padding(.leading, 8)
            }
            // With large type.
            VStack(alignment: .trailing, spacing: 0) {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 0) { keys }
                    VStack(alignment: .leading, spacing: 0) { keys }
                }
                CloseKey(close: close)
            }
        }
    }

    private var keys: some View { ForEach(screen.keys) { EventKey(key: $0).frame(maxWidth: .infinity) } }
}

/// Answers an invitation without opening it. Only the system's screen can, and making one takes long
/// enough to feel. So that comes once a key of ours is pressed, out of sight, and the one of the same
/// name on it is pressed in turn. One at a time, and apart from the keys, which can be scrolled away.
@MainActor
final class Replier: ObservableObject {
    static let answers: [(answer: Answer, title: String)] = [
        (.accepted, String(localized: "Accept")), (.maybe, String(localized: "Maybe")), (.declined, String(localized: "Decline"))]

    /// What is being sent, and to which.
    @Published private(set) var sending: (event: DayEvent, answer: Answer)?
    @Published private(set) var screen: EventScreen?
    /// The system's, for its question to point at.
    @Published private(set) var key: EventScreen.Key?

    /// - Parameter open: What to do when there is no such key.
    func give(_ answer: Answer, to event: DayEvent, in store: CalendarStore, else open: @escaping () -> Void) {
        guard sending == nil, let title = Self.answers.first(where: { $0.answer == answer })?.title else { return }
        sending = (event, answer)
        var isDone = false
        screen = store.screen(for: event, giving: answer) { isDone = true } as? EventScreen
        Task {
            // They come a moment after the screen does.
            for _ in 0..<50 where screen != nil && key == nil {
                try? await Task.sleep(for: .milliseconds(100))
                key = screen?.replies.first { $0.isEnabled && $0.title.localizedCaseInsensitiveCompare(title) == .orderedSame }
            }
            if let key {
                try? await Task.sleep(for: .milliseconds(50))    // until it is in its place
                key.press()
                // It may ask whether that is for all of a series, and be told to leave it.
                var quiet = 0, patience = 30
                while !isDone, quiet < patience {
                    try? await Task.sleep(for: .milliseconds(100))
                    if screen?.presentedViewController == nil { quiet += 1 } else { (quiet, patience) = (0, 10) }
                }
            }
            let isMissing = key == nil
            (sending, screen, key) = (nil, nil, nil)
            if isMissing { open() }
        }
    }
}

/// The keys to answer one with.
struct ReplyKeys: View {
    @ObservedObject var replier: Replier
    let event: DayEvent
    let give: (Answer) -> Void

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 0) { keys.frame(maxWidth: .infinity) }
            VStack(alignment: .leading, spacing: 0) { keys }
        }
        .frame(maxWidth: .infinity)
    }

    private var keys: some View {
        ForEach(Replier.answers, id: \.title) { answer, title in
            let isSending = replier.sending?.event.id == event.id, isThis = isSending && replier.sending?.answer == answer
            // Marked once it is given, not before.
            EventKey(key: EventScreen.Key(id: ObjectIdentifier(replier), title: title, isChosen: !isSending && event.answer == answer, isEnabled: replier.sending == nil || isThis, view: isThis ? replier.key?.view : nil) { give(answer) })
                .accessibilityLabel("\(title), \(event.title)")
        }
    }
}

private struct EventKey: View {
    let key: EventScreen.Key

    var body: some View {
        Button(action: key.press) {
            Text(key.title)
                .font(DR.type(.subheadline, key.isChosen ? .bold : .medium))
                .foregroundStyle(key.isDestructive ? DR.error : key.isChosen ? DR.accentInk : DR.ink)
                .overlay(alignment: .bottom) { if key.isChosen { DR.accentInk.frame(height: 2).offset(y: 5) } }
                .frame(minWidth: 44, minHeight: 44)
                .lineLimit(1).fixedSize()
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!key.isEnabled)
        .accessibilityAddTraits(key.isChosen ? .isSelected : [])
        .background { if let view = key.view { Placed(view: view) } }
    }

    private struct Placed: UIViewRepresentable {
        let view: UIView
        func makeUIView(context: Context) -> UIView { UIView() }
        func updateUIView(_ place: UIView, context: Context) {
            guard view.superview !== place else { return }
            view.isHidden = true    // from VoiceOver too, or it is read out twice
            view.frame = place.bounds
            view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            place.addSubview(view)
        }
    }
}

private struct CloseKey: View {
    let close: () -> Void
    var body: some View { Button("Close", action: close).buttonStyle(MainKeyStyle()).lineLimit(1).fixedSize() }
}
