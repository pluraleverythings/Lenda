import SwiftUI

/// What the keys and the page can do that doesn't show. Each is said now and then, one at a
/// time, until it has been done once or said often enough.
enum Nudge: String, CaseIterable {
    case week, add, calendars

    private static let enough = 3
    private var key: String { "nudge.\(rawValue)" }

    var text: LocalizedStringKey {
        switch self {
        case .week: "Swipe up for next week"
        case .add: "Hold + to say an event"
        case .calendars: "Hold for all calendars"
        }
    }

    /// The one said least of those that are of use here.
    static func next(inWeek: Bool, speaks: Bool, in settings: UserDefaults = .standard) -> Nudge? {
        allCases.filter { ($0 != .week || inWeek) && ($0 != .add || speaks) && settings.integer(forKey: $0.key) < enough }
            .min { settings.integer(forKey: $0.key) < settings.integer(forKey: $1.key) }
    }

    func said(in settings: UserDefaults = .standard) { settings.set(settings.integer(forKey: key) + 1, forKey: key) }
    func learnt(in settings: UserDefaults = .standard) { settings.set(Self.enough, forKey: key) }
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
