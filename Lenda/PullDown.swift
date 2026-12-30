import SwiftUI

/// Lets a panel be pulled down and away from anywhere on it, its keys included. The finger is the
/// scroll view's own, so a scroll that gets to the top goes on as the pull.
@Observable
final class PullDown: NSObject {
    fileprivate(set) var distance: CGFloat = 0
    @ObservationIgnored fileprivate var close: () -> Void = {}
    @ObservationIgnored private var isClosing = false
    @ObservationIgnored private var last: CGFloat = 0
    @ObservationIgnored private var height: CGFloat = 0

    /// Far enough down, or on its way there when let go.
    static func isAway(distance: CGFloat, speed: CGFloat, height: CGFloat) -> Bool {
        distance > 0 && distance + speed * 0.2 > min(height / 2, 120)
    }

    @objc fileprivate func moved(_ finger: UIPanGestureRecognizer) {
        guard let page = finger.view as? UIScrollView else { return }
        let top = -page.adjustedContentInset.top
        switch finger.state {
        case .began:
            last = 0
            height = page.bounds.inset(by: page.adjustedContentInset).height    // without what is under the keyboard
        case .changed:
            let y = finger.translation(in: nil).y, step = y - last    // in the window, because the panel moves along
            last = y
            if distance > 0 || (step > 0 && page.contentOffset.y <= top) {
                distance = max(0, distance + step)
                page.contentOffset.y = top
            } else if page.contentSize.height <= height {
                page.contentOffset.y = top    // nothing to scroll to
            }
        default:
            letGo(speed: finger.state == .ended ? finger.velocity(in: nil).y : -.infinity, height: height)
        }
    }

    func drag(to distance: CGFloat) { self.distance = max(0, distance) }

    func letGo(speed: CGFloat, height: CGFloat) {
        guard distance > 0, !isClosing else { return }
        let isAway = Self.isAway(distance: distance, speed: speed, height: height)
        if !isAway { withAnimation(.snappy(duration: 0.25)) { distance = 0 } }
        if isAway {
            isClosing = true
            close()
        }
    }
}

extension View {
    /// For what is in the scroll view.
    func pulls(_ pull: PullDown, close: @escaping () -> Void) -> some View { background { Finger(pull: pull, close: close) } }
    /// For the panel around it.
    func pulled(by pull: PullDown) -> some View { modifier(Pulled(pull: pull)) }
}

/// Apart, so that only this is worked out again as the finger moves.
private struct Pulled: ViewModifier {
    let pull: PullDown
    func body(content: Content) -> some View { content.offset(y: pull.distance) }
}

/// Finds the scroll view it is in.
private struct Finger: UIViewRepresentable {
    let pull: PullDown
    let close: () -> Void

    func makeUIView(context: Context) -> Probe {
        let probe = Probe()
        probe.pull = pull
        probe.isUserInteractionEnabled = false
        return probe
    }
    func updateUIView(_ probe: Probe, context: Context) { pull.close = close }

    final class Probe: UIView {
        var pull: PullDown?

        override func didMoveToWindow() {
            guard window != nil, let pull else { return }
            let page = sequence(first: self as UIView, next: \.superview).first { $0 is UIScrollView } as? UIScrollView
            page?.panGestureRecognizer.addTarget(pull, action: #selector(PullDown.moved))    // once, however often it is added
        }
    }
}
