import EventKitUI
import SwiftUI

/// Everything about an event on the system's own screen: notes, people, alerts, editing and
/// deleting. It is also the only way for an app to answer an invitation.
final class EventScreen: UINavigationController {
    private var closer: Closer?

    convenience init(event: EKEvent, close: @escaping () -> Void) {
        let screen = EKEventViewController()
        screen.event = event
        screen.allowsEditing = true
        screen.allowsCalendarPreview = true
        self.init(rootViewController: screen)
        closer = Closer(close: close)
        screen.delegate = closer
    }

    /// Apart from the screen, because the system's holds on to its delegate and neither
    /// would ever go away.
    private final class Closer: NSObject, EKEventViewDelegate {
        let close: () -> Void
        init(close: @escaping () -> Void) { self.close = close }

        /// Done, answered or deleted.
        func eventViewController(_ controller: EKEventViewController, didCompleteWith action: EKEventViewAction) { close() }
    }
}

/// The sheet with that screen, or a word on why there is none.
struct EventSheet: View {
    let store: CalendarStore
    let event: DayEvent

    @State private var screen: UIViewController?
    @State private var isMissing = false

    var body: some View {
        Group {
            if let screen {
                Hosted(controller: screen).ignoresSafeArea()
            } else if isMissing {
                ContentUnavailableView("This event has changed", systemImage: "calendar",
                                       description: Text("It was moved or removed. Open it again from its day."))
            }
        }
        .onAppear {
            guard screen == nil else { return }
            screen = store.screen(for: event) { [store] in store.closeOpened() }    // not self, which holds the screen
            isMissing = screen == nil
        }
    }

    private struct Hosted: UIViewControllerRepresentable {
        let controller: UIViewController
        func makeUIViewController(context: Context) -> UIViewController { controller }
        func updateUIViewController(_ controller: UIViewController, context: Context) {}
    }
}
