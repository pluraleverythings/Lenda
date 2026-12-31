import SwiftUI

/// Where the agenda is, in days. Everything that moves on screen is worked out from it.
/// Observable, and not an `ObservableObject`, so that while the knob runs only the knob is redrawn.
@MainActor @Observable
final class Reel {
    fileprivate(set) var position: Double
    @ObservationIgnored fileprivate(set) var track: DayTrack
    /// Set while something other than the scroll view is moving it.
    @ObservationIgnored var isHeld = false
    /// Set while the year knob is large, from a hold on it until something else is touched.
    var isZoomed = false
    private var dialled: Double?
    @ObservationIgnored private var following: Task<Void, Never>?
    private var spin: Ticker?
    /// The page is where the wheel is still running to.
    @ObservationIgnored private var isPageAhead = false
    @ObservationIgnored fileprivate var scroll: ((Double, Bool) -> Void)?
    @ObservationIgnored fileprivate var trackChanged: (() -> Void)?

    init(position: Double, range: ClosedRange<Int>) {
        self.position = position
        track = DayTrack(range: range)
    }

    var topDay: Int { track.topDay(at: position) }

    func move(to target: Double, animated: Bool = false) {
        if stopWheel() { (dialled, isHeld) = (nil, false) }
        let target = track.clamp(target)
        if let scroll { scroll(target, animated) } else { position = target }
    }

    /// Where the knob is. Under a finger it runs ahead of the page, which takes longer to
    /// draw than the finger takes to pass a day.
    var dial: Double { dialled ?? position }
    var dialDay: Int { track.topDay(at: dial) }

    /// Turns the knob. The page follows when it pauses, or every so often if it doesn't.
    func turn(to target: Double) {
        dialled = track.clamp(target)
        guard following == nil else { return }
        following = Task { [weak self] in
            for _ in 0..<4 {
                let day = self?.dialDay
                try? await Task.sleep(for: .milliseconds(60))
                if Task.isCancelled { return }
                if self?.dialDay == day { break }
            }
            guard let self else { return }
            following = nil
            follow()
        }
    }

    /// Opens the day the knob is at. One that is open already stays where it was read to, but
    /// a page still on its way elsewhere stops there.
    private func follow() {
        move(to: dialDay == topDay ? track.rest(near: position) : Double(dialDay))
    }

    /// Keeps the knob with a page of weeks under a finger, which is between days. Nil once that rests.
    /// A knob that is being turned, or still runs, goes its own way.
    func follow(swipe day: Double?) {
        if !isHeld, !isRunning { dialled = day.map(track.clamp) }
    }

    /// Lets the wheel run by itself. The page turns when it has come to rest.
    func run(_ coast: Coast) {
        stopWheel()
        isPageAhead = false
        following?.cancel()
        following = nil
        isHeld = true
        // Holds on to this until it stops, which is never long.
        spin = Ticker { [self] time in
            if let place = coast.position(after: time) {
                dialled = place
            } else {
                dialled = coast.target
                endTurn()
            }
        }
    }

    /// Opens a day at once, while the wheel runs in to it, from no further than two months.
    func jump(to target: Double, taking seconds: Double) {
        let target = track.clamp(target), start = min(target + 60, max(target - 60, dial))
        move(to: target)
        dialled = start
        run(Coast(from: start, to: target, taking: seconds))
        isPageAhead = true
    }

    /// Ends a run early, for something that is about the day on the page. That is the one a
    /// thrown wheel has got to, or the one that was jumped to.
    func finishRun() {
        guard stopWheel() else { return }
        if isPageAhead { (dialled, isHeld) = (nil, false) } else { endTurn() }
    }

    /// Whether it was running.
    @discardableResult
    func stopWheel() -> Bool {
        guard let spin else { return false }
        spin.stop()
        self.spin = nil
        return true
    }
    var isRunning: Bool { spin != nil }

    /// Lets go of the knob.
    func endTurn() {
        stopWheel()
        isHeld = false
        following?.cancel()
        following = nil
        follow()
        dialled = nil
    }

    /// Reports the full height of the day on top.
    func measured(_ day: Int, height: CGFloat) {
        let old = track
        track.measured(day, height: height)
        if track != old { trackChanged?() }
    }
}

/// Calls with every frame of the screen until told to stop, and says how long it has been.
@MainActor
private final class Ticker: NSObject {
    private let start = CACurrentMediaTime()
    private let tick: (Double) -> Void
    private lazy var link = CADisplayLink(target: self, selector: #selector(step))

    init(tick: @escaping (Double) -> Void) {
        self.tick = tick
        super.init()
        link.add(to: .main, forMode: .common)
    }

    /// Has to be called: until then the screen keeps it.
    func stop() { link.invalidate() }

    @objc private func step(_ link: CADisplayLink) { tick(link.targetTimestamp - start) }
}

/// Native scrolling over a `DayTrack`. The content stays put and draws itself from
/// `reel.position`, so days can change size as they move without the scrolling and the
/// layout chasing each other.
struct DayScroller<Content: View>: UIViewControllerRepresentable {
    let reel: Reel
    let isShown: Bool
    /// What a swipe to the left does.
    let swiped: () -> Void
    @ViewBuilder let content: () -> Content

    func makeUIViewController(context: Context) -> DayScrollController {
        let host = UIHostingController(rootView: content())
        host.safeAreaRegions = []    // days run on under the home indicator
        let controller = DayScrollController(reel: reel, content: host)
        controller.view.addGestureRecognizer(Swipe(.leading, action: swiped))
        return controller
    }

    func updateUIViewController(_ controller: DayScrollController, context: Context) {
        controller.isShown = isShown
    }
}

/// A finger that sets off sideways, at any speed, and acts while it is still on its way. UIKit's,
/// because once a finger rests on a dial that has the touch, and this doesn't.
final class Swipe: UIPanGestureRecognizer, UIGestureRecognizerDelegate {
    /// 1 for the right, -1 for the left.
    private let side: CGFloat
    private let action: () -> Void

    init(_ edge: HorizontalEdge, action: @escaping () -> Void) {
        side = edge == .trailing ? 1 : -1
        self.action = action
        super.init(target: nil, action: nil)
        maximumNumberOfTouches = 1
        addTarget(self, action: #selector(moved))
        delegate = self
    }

    @objc private func moved() {
        guard state == .changed, translation(in: view).x * side > 40 else { return }
        state = .cancelled    // once is enough
        action()
    }

    func gestureRecognizerShouldBegin(_ own: UIGestureRecognizer) -> Bool {
        let speed = velocity(in: view)
        return speed.x * side > abs(speed.y) * 1.5
    }

    /// Scrolling waits to hear which way the finger went, which it knows as soon as it moves.
    func gestureRecognizer(_ own: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
        (other.view as? UIScrollView)?.panGestureRecognizer === other
    }
}

/// Lets the weeks' scroll view, which it is in, be swiped as well.
struct SwipeReader: UIViewRepresentable {
    /// The one it goes to.
    let edge: HorizontalEdge
    let action: () -> Void

    func makeUIView(context: Context) -> Probe { Probe(swipe: Swipe(edge, action: action)) }
    func updateUIView(_ view: Probe, context: Context) {}

    final class Probe: UIView {
        private let swipe: Swipe

        init(swipe: Swipe) {
            self.swipe = swipe
            super.init(frame: .zero)
            isUserInteractionEnabled = false
        }

        required init?(coder: NSCoder) { fatalError("not used") }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            var view = superview
            while let next = view, !(next is UIScrollView) { view = next.superview }
            view?.addGestureRecognizer(swipe)    // moves it, if it was on another
            (view as? UIScrollView)?.scrollsToTop = false    // the top is ten years ago
        }
    }
}

/// Tells how far the pages it lies in were swiped, in pages, and whether they have come to rest.
/// Says nothing when they move by themselves.
struct PageReader: UIViewRepresentable {
    let swiped: (_ page: Double, _ isAtRest: Bool) -> Void

    func makeUIView(context: Context) -> Probe { Probe() }
    func updateUIView(_ view: Probe, context: Context) { view.swiped = swiped }

    final class Probe: UIView {
        var swiped: ((Double, Bool) -> Void)?
        private var offset: NSKeyValueObservation?
        private weak var pages: UIScrollView?
        private var isSwiping = false

        override func didMoveToWindow() {
            super.didMoveToWindow()
            var view = superview
            while let next = view, !(next is UIScrollView) { view = next.superview }
            pages?.panGestureRecognizer.removeTarget(self, action: #selector(lifted))
            pages = window == nil ? nil : view as? UIScrollView
            offset = pages?.observe(\.contentOffset) { [weak self] _, _ in MainActor.assumeIsolated { self?.moved() } }
            pages?.panGestureRecognizer.addTarget(self, action: #selector(lifted))
        }

        /// It may be right on a page, and move no more.
        @objc private func lifted(_ pan: UIPanGestureRecognizer) {
            if isSwiping, [.ended, .cancelled].contains(pan.state) { moved() }
        }

        private func moved() {
            guard let pages, pages.bounds.height > 0 else { return }
            let isTouched = pages.isTracking && ![.ended, .cancelled].contains(pages.panGestureRecognizer.state)
            let page = pages.contentOffset.y / pages.bounds.height
            let isOnPage = abs(page - page.rounded()) * pages.bounds.height < 0.5
            guard isSwiping || isTouched || pages.isDecelerating else { return }
            isSwiping = isTouched || pages.isDecelerating && !isOnPage
            swiped?(isOnPage ? page.rounded() : page, !isSwiping)
        }
    }
}

final class DayScrollController: UIViewController, UIScrollViewDelegate {
    private let reel: Reel
    private let content: UIViewController
    private let scrollView = ScrollView()
    /// Out of sight the content is taken out, still built. Merely hidden, VoiceOver finds it.
    var isShown = true {
        didSet {
            guard isViewLoaded, isShown != oldValue else { return }
            if isShown { scrollView.addSubview(content.view); pinContent() } else { content.view.removeFromSuperview() }
        }
    }
    /// Where an animated move is going. Kept as a position, because the distance to it
    /// changes if a tall day is measured on the way.
    private var goal: Double?
    /// Where the finger went down, until the scroll it started has come to rest.
    private var dragStart: Double?

    init(reel: Reel, content: UIViewController) {
        self.reel = reel
        self.content = content
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func viewDidLoad() {
        super.viewDidLoad()
        scrollView.showsVerticalScrollIndicator = false
        scrollView.contentInsetAdjustmentBehavior = .never
        scrollView.decelerationRate = .normal
        scrollView.scrollsToTop = false    // the top is ten years ago
        scrollView.step = { [reel] in reel.move(to: reel.track.step($0, from: reel.position)) }
        view.addSubview(scrollView)
        addChild(content)
        content.view.backgroundColor = .clear
        if isShown { scrollView.addSubview(content.view) }
        content.didMove(toParent: self)
        reel.scroll = { [weak self] target, animated in
            guard let self else { return }
            // Ends the scroll before without a word to the delegate, which would answer by
            // sending the page back to where that was going, against this one.
            scrollView.delegate = nil
            scrollView.setContentOffset(scrollView.contentOffset, animated: false)
            scrollView.delegate = self
            goal = animated ? target : nil
            dragStart = nil
            scrollView.setContentOffset(CGPoint(x: 0, y: self.reel.track.offset(for: target)), animated: animated)
        }
        reel.trackChanged = { [weak self] in self?.fitTrack() }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        // The end of a tall day should come to rest clear of the knob and the keys. On a phone
        // on its side they are off to the right, and there is no height to spare.
        let isLow = view.bounds.height < DR.lowPage
        let viewport = view.bounds.height - (isLow ? view.window?.safeAreaInsets.bottom ?? 0 : Knob.outer)
        guard scrollView.frame != view.bounds || reel.track.viewport != viewport else { return }
        scrollView.delegate = nil
        scrollView.frame = view.bounds
        reel.track.viewport = viewport
        fitTrack()
    }

    override func viewSafeAreaInsetsDidChange() {
        super.viewSafeAreaInsetsDidChange()
        view.setNeedsLayout()
    }

    /// Fits the scroll view to the track again, staying at the same position.
    private func fitTrack() {
        scrollView.delegate = nil    // the offset changes here, but nothing has scrolled
        scrollView.contentSize = CGSize(width: view.bounds.width, height: reel.track.length + view.bounds.height)
        let offset = reel.track.offset(for: reel.position)
        if abs(scrollView.contentOffset.y - offset) > 0.5 { scrollView.contentOffset.y = offset }
        scrollView.delegate = self
        pinContent()
        if let goal {
            reel.move(to: goal, animated: true)
        } else if !scrollView.isTracking, !scrollView.isDecelerating, !reel.isHeld {
            settle()    // the day may fit now, and shouldn't stay partly off the top
        }
    }

    private func pinContent() {
        content.view.frame = CGRect(origin: scrollView.contentOffset, size: scrollView.bounds.size)
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        pinContent()
        reel.position = reel.track.position(at: scrollView.contentOffset.y)
    }

    func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
        reel.finishRun()
        goal = nil
        dragStart = reel.position
    }

    func scrollViewWillEndDragging(_ scrollView: UIScrollView, withVelocity velocity: CGPoint,
                                   targetContentOffset: UnsafeMutablePointer<CGPoint>) {
        let target = reel.track.position(at: targetContentOffset.pointee.y)
        targetContentOffset.pointee.y = reel.track.offset(for: reel.track.rest(near: target, from: dragStart))
    }

    /// A touch can stop the scroll anywhere, and a tall day is only measured on the way.
    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) { settle() }
    func scrollViewDidEndScrollingAnimation(_ scrollView: UIScrollView) {
        // Also called for an animation that a re-fit cut short; that one carries on.
        if let goal, abs(reel.track.offset(for: goal) - scrollView.contentOffset.y) > 0.5 {
            reel.move(to: goal, animated: true)
        } else {
            goal = nil
            settle()
        }
    }
    func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate: Bool) {
        if !willDecelerate { settle() }
    }

    private func settle() {
        let rest = reel.track.rest(near: reel.position, from: dragStart)
        if abs(reel.track.offset(for: rest) - scrollView.contentOffset.y) > 0.5 { reel.move(to: rest, animated: true) }
    }

    /// VoiceOver's three-finger swipe moves a day, or a screenful of a long one.
    private final class ScrollView: UIScrollView {
        var step: ((Int) -> Void)?

        override func accessibilityScroll(_ direction: UIAccessibilityScrollDirection) -> Bool {
            switch direction {
            case .up: step?(-1)
            case .down: step?(1)
            default: return false
            }
            UIAccessibility.post(notification: .pageScrolled, argument: nil)
            return true
        }
    }
}
