import SwiftUI

/// What the keys and the page can do that doesn't show. Each is pointed out now and then, until it
/// has been done once or said often enough. Those that matter most come first.
enum Nudge: String, CaseIterable {
    case dial, weekend, week, month, add, calendars

    private static let enough = 3
    private var key: String { "nudge.\(rawValue)" }

    var text: LocalizedStringKey {
        switch self {
        case .dial: "Swipe up on the dial to enlarge it"
        case .weekend: "Tap week again for the weekend"
        case .week: "Swipe up for next week"
        case .month: "Swipe up for next month"
        case .add: "Hold + to say an event"
        case .calendars: "Hold for all calendars"
        }
    }

    /// Its key is at the top of the page.
    var isAbove: Bool { self == .weekend }

    /// The one said least of those that are of use on a page and weren't said since the app was opened.
    static func next(on page: AgendaPage, speaks: Bool, besides said: Set<Nudge> = [], in settings: UserDefaults = .standard) -> Nudge? {
        allCases.filter { nudge in
            let isOfUse = switch nudge {
            case .week, .weekend: page == .week
            case .month: page == .month
            case .add: speaks
            case .dial, .calendars: true
            }
            return isOfUse && !said.contains(nudge) && nudge.count(in: settings) < enough
        }
        .min { $0.count(in: settings) < $1.count(in: settings) }
    }

    func count(in settings: UserDefaults = .standard) -> Int { settings.integer(forKey: key) }
    func said(in settings: UserDefaults = .standard) { settings.set(count(in: settings) + 1, forKey: key) }
    func learnt(in settings: UserDefaults = .standard) { if count(in: settings) < Self.enough { settings.set(Self.enough, forKey: key) } }
    /// All of them from the start.
    static func startOver(in settings: UserDefaults = .standard) { allCases.forEach { settings.removeObject(forKey: $0.key) } }
}

/// The words, over the keys they are about.
struct NudgeLabel: View {
    let nudge: Nudge

    var body: some View {
        Text(nudge.text)
            .font(DR.type(.footnote, .medium)).foregroundStyle(DR.onAccentKey)
            .lineLimit(1).minimumScaleFactor(0.7)
            .padding(.horizontal, 12).frame(minHeight: 30)
            .background(DR.accentKey, in: Capsule())
            .shadow(color: .black.opacity(0.2), radius: 4, y: 1)
            .allowsHitTesting(false)
            .accessibilityHidden(true)    // the keys have hints of their own
    }
}

extension View {
    /// Goes down and stays there for a moment, like a key that is held.
    func dips(_ isNudged: Bool) -> some View { modifier(Dipping(isNudged: isNudged)) }
}

private struct Dipping: ViewModifier {
    let isNudged: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content.keyframeAnimator(initialValue: 1.0, trigger: isNudged && !reduceMotion) { key, size in
            key.scaleEffect(size)
        } keyframes: { _ in
            let low = isNudged && !reduceMotion ? 0.82 : 1
            CubicKeyframe(low, duration: 0.2)
            LinearKeyframe(low, duration: 0.7)
            SpringKeyframe(1, duration: 0.4, spring: .bouncy)
        }
    }
}
