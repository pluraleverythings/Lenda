import SwiftUI

/// Pages below each other, as high as the screen, for weeks and for months.
struct Pages<Content: View>: View {
    let indices: ClosedRange<Int>
    let page: Int
    /// Set while it shows that there is more below.
    let nudged: Bool
    /// To another page.
    let turn: (Int) -> Void
    /// To this far between two pages, and whether it rests there.
    let swiped: (Double, Bool) -> Void
    /// Swiped to the right.
    let leave: () -> Void
    /// Swiped the way that has nothing.
    let stray: () -> Void
    /// A page, and how much of its height is under the home indicator.
    @ViewBuilder let content: (Int, CGFloat) -> Content

    @Environment(\.isInSight) private var isInSight
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { proxy in
            let height = proxy.size.height + proxy.safeAreaInsets.bottom    // on under the home indicator
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(indices, id: \.self) { index in
                        // Pages that were passed stay, so only those near have content.
                        Color.clear.frame(width: proxy.size.width, height: height).overlay {
                            if abs(index - page) <= 1 { content(index, proxy.safeAreaInsets.bottom) }
                        }
                        .clipped()
                        .environment(\.isInSight, isInSight && index == page)    // or VoiceOver would read on into the next
                    }
                }
                .scrollTargetLayout()
                .background { PageReader { swiped(Double(indices.lowerBound) + $0, $1) } }
                .background { SwipeReader(edge: .trailing, action: leave) }
                .background { SwipeReader(edge: .leading, action: stray) }
                // Up a little and back, so that the next one looks in.
                .keyframeAnimator(initialValue: 0.0, trigger: nudged && !reduceMotion) { pages, lift in
                    pages.offset(y: -lift)
                } keyframes: { _ in
                    let lift = nudged && !reduceMotion ? 110.0 : 0
                    CubicKeyframe(lift, duration: 0.35)
                    LinearKeyframe(lift, duration: 0.35)
                    SpringKeyframe(0, duration: 0.6, spring: .bouncy)
                }
            }
            .scrollTargetBehavior(.paging)
            .scrollPosition(id: Binding { page } set: { if let next = $0, next != page { turn(next) } })
            .scrollIndicators(.hidden)
            .frame(height: height)
            .ignoresSafeArea(edges: .bottom)
        }
    }
}
